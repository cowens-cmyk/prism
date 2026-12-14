import AppKit
import Foundation
import LightsCore
import Observation
import SwiftUI
import SystemConfiguration

@MainActor
@Observable
final class AppModel {
    let rig = Rig.hope
    let store: ShowStore = {
        #if DEBUG
        // A test copy that leaves the real show and its Desktop copy alone.
        if let folder = ProcessInfo.processInfo.environment["HL_SHOW_FOLDER"] {
            return ShowStore(folder: URL(fileURLWithPath: folder, isDirectory: true))
        }
        #endif
        return ShowStore.standard
    }()
    /// Keeps the window on the right display (Settings › General).
    let windowKeeper = WindowKeeper()

    private(set) var show: Show
    var selectedCueID: String?
    private(set) var liveCueID: String?
    /// The cue waiting for its note from Screens. Learn gives up after 30
    /// seconds: left on, it would take the next note of the service.
    var learningCueID: String? {
        didSet {
            learnTimeout?.cancel()
            guard learningCueID != nil else { return }
            learnTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { self?.learningCueID = nil }
            }
        }
    }
    private var learnTimeout: Task<Void, Never>?
    private(set) var lastNote: (note: Int, source: String, at: Date)?
    private(set) var midiStatus = MIDIListener.Status()
    /// Anything else sending sACN to our universes, Lightkey most likely.
    private(set) var otherSources: [SACNMonitor.Source] = []
    private(set) var networks: [NetworkInterface] = []
    private(set) var saveError: String?
    /// When the show was last written, for the window's "Saved" note.
    private(set) var lastSaved: Date?

    // MARK: Settings, per Mac

    /// "all", or one interface name ("en0").
    var networkChoice: String { didSet { defaults.set(networkChoice, forKey: "network"); applyNetwork() } }
    /// Node IPs for sACN unicast, comma separated. Empty: multicast only.
    /// Set from Settings when the field is committed, not per keystroke: typing
    /// 10.0.0.150 shouldn't send to 10.0.0.1 and 10.0.0.15 on the way.
    var unicastText: String { didSet { defaults.set(unicastText, forKey: "unicast"); applyNetwork() } }
    /// The channel Screens sends on (its Prism & MIDI setting, 16 by
    /// default); 0 takes any. A keyboard on another channel playing middle C
    /// must not fire Walk-in.
    var midiChannel: Int { didSet { defaults.set(midiChannel, forKey: "midiChannel") } }
    var listensToAllMIDI: Bool { didSet { defaults.set(listensToAllMIDI, forKey: "allMIDI"); midi.setListensToEverything(listensToAllMIDI) } }
    /// Off: Screens' notes are ignored and only clicks change the lights.
    var followsScreens: Bool { didSet { defaults.set(followsScreens, forKey: "followScreens") } }
    /// "dark" (the default), "light" or "system".
    var appearance: String { didSet { defaults.set(appearance, forKey: "appearance") } }
    var colorScheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "system": nil
        default: .dark
        }
    }
    var outputEnabled: Bool { didSet { defaults.set(outputEnabled, forKey: "output"); engine.setOutputEnabled(outputEnabled) } }
    /// On: a Screens background with more than one colour gives each SlimPAR
    /// group (Screen, Ceiling, Floor) its own. Off: one colour on all of
    /// them, as matching first worked. Changing it re-colours the songs from
    /// the plan, and the live song at once.
    var slimparColorsPerGroup: Bool {
        didSet {
            guard slimparColorsPerGroup != oldValue else { return }
            defaults.set(slimparColorsPerGroup, forKey: "slimparColorsPerGroup")
            recolourFromScreens()
        }
    }

    // MARK: Schedule (the rest is in AppModel+Schedule.swift)

    let scheduleStore: ScheduleStore
    /// Change it through `updateSchedule`, which saves.
    var schedule: Schedule
    /// The next change, refreshed on each check and edit.
    var scheduleNext: Schedule.Occurrence?
    /// The last change the schedule made, for the window to show.
    var scheduleLast: (at: Date, text: String)?
    /// A change that fell due while Screens was running a service.
    var scheduleWaiting: Schedule.Occurrence?
    var scheduleError: String?
    /// The Schedule sheet, opened from the toolbar or the Cue menu.
    var showsSchedule = false
    /// The big power button over the window (PowerView.swift). Up whenever
    /// the lights go off; away when someone closes it or Screens starts
    /// sending cues.
    var showsPower = false
    @ObservationIgnored var scheduleChecked = Date()

    let defaults = UserDefaults.standard
    /// When the live cue went up, for the schedule's catch-up at launch.
    static let liveSinceKey = "liveCueSince"
    private let sender: SACNSender
    private let engine: LightEngine
    private var monitor: SACNMonitor!
    private var midi: MIDIListener!
    private var saveTask: Task<Void, Never>?
    private var activity: NSObjectProtocol?

    init() {
        defaults.register(defaults: ["network": "all", "followScreens": true, "output": true, "appearance": "dark",
                                     "slimparColorsPerGroup": true])
        appearance = defaults.string(forKey: "appearance") ?? "dark"
        networkChoice = defaults.string(forKey: "network") ?? "all"
        unicastText = defaults.string(forKey: "unicast") ?? ""
        midiChannel = defaults.object(forKey: "midiChannel") as? Int ?? 16
        screensHost = defaults.string(forKey: "screensHost") ?? "127.0.0.1"
        screensPort = defaults.object(forKey: "screensPort") as? Int ?? ScreensAPI.defaultPort
        #if DEBUG
        // Tests against a stand-in Screens without touching the keychain
        // (reading the release's item from a Debug build makes macOS ask).
        screensKey = ProcessInfo.processInfo.environment["HL_SCREENS_KEY"] ?? Keychain.read()
        #else
        screensKey = Keychain.read()
        #endif
        claudeEnabled = defaults.bool(forKey: "claude")
        #if DEBUG
        claudeKey = ProcessInfo.processInfo.environment["HL_CLAUDE_KEY"] ?? Keychain.read(service: Keychain.claude)
        #else
        claudeKey = Keychain.read(service: Keychain.claude)
        #endif
        #if DEBUG
        if let port = ProcessInfo.processInfo.environment["HL_CLAUDE_PORT"].flatMap(UInt16.init) { claudePort = port }
        #endif
        listensToAllMIDI = defaults.bool(forKey: "allMIDI")
        followsScreens = defaults.bool(forKey: "followScreens")
        outputEnabled = defaults.bool(forKey: "output")
        slimparColorsPerGroup = defaults.bool(forKey: "slimparColorsPerGroup")

        // One CID per Mac, kept: nodes and the monitor tell sources apart by it.
        let cid = defaults.string(forKey: "cid").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(cid.uuidString, forKey: "cid")
        sender = SACNSender(cid: cid)
        engine = LightEngine(rig: rig, sink: sender)
        scheduleStore = ScheduleStore(folder: store.folder)
        schedule = scheduleStore.load().pruned(now: Date())
        show = store.load()
        selectedCueID = show.cues.first?.id

        monitor = SACNMonitor(ownCID: cid, universes: rig.universes) { [weak self] sources in
            Task { @MainActor in self?.otherSources = sources }
        }
        midi = MIDIListener(
            onNote: { [weak self] channel, note, source in
                // The main queue keeps notes in the order they arrived.
                DispatchQueue.main.async { self?.handle(note: note, channel: channel, source: source) }
            },
            onStatus: { [weak self] status in
                Task { @MainActor in self?.midiStatus = status }
            })
    }

    func start() {
        // App Nap would slow the 40 Hz timer whenever the window is hidden,
        // and a sleeping Mac takes the lights with it.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .latencyCritical],
            reason: "Sending lighting cues")
        applyNetwork()
        engine.setOutputEnabled(outputEnabled)
        engine.start()
        midi.start(listensToEverything: listensToAllMIDI)
        // Once per Mac, for a show saved before the blinders sat at 1%.
        if !defaults.bool(forKey: "blinderFloorApplied") {
            edit { $0.liftBlindersToFloor() }
            defaults.set(true, forKey: "blinderFloorApplied")
        }
        if !defaults.bool(forKey: "matchingDefaultsApplied") {
            edit { $0.applyMatchingDefaults() }
            defaults.set(true, forKey: "matchingDefaultsApplied")
        }
        // Once per Mac, when colours per group arrive: the next plan check
        // takes every song's background again.
        if !defaults.bool(forKey: "slimparGroupsApplied") {
            defaults.removeObject(forKey: Self.seenBackgroundsKey)
            defaults.set(true, forKey: "slimparGroupsApplied")
        }
        // Once more when the rule found more colours per background
        // (orange, pink and purple as three): every song takes it again.
        if !defaults.bool(forKey: "slimparGroupsWiderApplied") {
            defaults.removeObject(forKey: Self.seenBackgroundsKey)
            defaults.set(true, forKey: "slimparGroupsWiderApplied")
        }
        if !defaults.bool(forKey: "songSlimparsDimmed") {
            edit { [rig] in $0.dimSongSlimpars(rig: rig) }
            defaults.set(true, forKey: "songSlimparsDimmed")
        }
        // Back to what was up before the app quit, so a restart mid-service
        // doesn't drop the room to black. With no fade: the engine starts
        // from a dark frame, so any fade would black the room out first and
        // climb back, while the nodes are most likely still holding this look.
        // Unless the schedule changed the lights while Prism was closed (a
        // 4 PM off missed by opening at 4:20): then that change, outside
        // service times.
        let liveSinceSaved = defaults.object(forKey: Self.liveSinceKey) as? Date
        if let missed = schedule.catchUp(liveSince: liveSinceSaved, now: Date()),
           let id = missed.cueID, let cue = cue(id) {
            go(cue, fade: 0)
            noteCaughtUp(missed)
        } else if let id = defaults.string(forKey: "liveCue"), let cue = cue(id) {
            go(cue, fade: 0)
            // Putting the same scene back isn't a new one: a later restart
            // still sees the change it missed.
            if let liveSinceSaved { defaults.set(liveSinceSaved, forKey: Self.liveSinceKey) }
        }
        if !lightsAreOn { showsPower = true }
        watchNetworks()
        applyClaude()
        startBackgroundChecks()
        if screensAPI.isSetUp { _ = liveFeed(screensAPI) }
        startSchedule()
        // The show file on the Desktop is there from the first launch, not
        // only once something has been changed.
        saveNow()
    }

    func shutdown() {
        mcpHost?.stop()
        saveNow()
        engine.shutdown()
        monitor.stop()
    }

    // MARK: Cues

    func cue(_ id: String?) -> Cue? { show.cue(id) }

    var blackoutCue: Cue? { show.cue("blackout") }

    /// What the window's background glows with: the colours in the room.
    /// Nothing up, nothing lit.
    var ambientGlows: [Glow] {
        guard outputEnabled, let live = liveLook else { return [] }
        return live.glows(in: rig)
    }

    /// How long the background takes to follow: the live cue's fade.
    var ambientFade: Double { cue(liveCueID)?.fade ?? 1.5 }

    func go(_ cue: Cue, fade: TimeInterval? = nil) {
        // The editor follows what's live, so the right side always shows the
        // cue in the room, whether Screens, Claude or a click put it up.
        defer { selectedCueID = cue.id }
        if ScreensFollower.keepsFollowing(firing: cue.id, liveCueID: liveCueID, followingCueID: followingCueID) {
            // Go on the song that's up (or Screens sending its note again)
            // keeps Screens' colour rather than swinging away and back.
            engine.go(liveLook ?? cue, fade: fade)
            return
        }
        stopFollowingScreens()
        screensColor = nil
        liveSince = Date()
        engine.go(cue, fade: fade)
        liveCueID = cue.id
        defaults.set(cue.id, forKey: "liveCue")
        defaults.set(liveSince, forKey: Self.liveSinceKey)
        if cue.id == Cue.blackoutID { showsPower = true }
        // However the cue went up (Screens, a click, Claude, a relaunch), a
        // cue that matches Screens asks for the background on screen now.
        if cue.followsScreensBackground {
            matchScreensBackground(for: cue.id)
        } else {
            watchScreensSlide(for: cue.id)
        }
    }

    func go(id: String?) {
        if let cue = cue(id) { go(cue) }
    }

    /// Every change to the show comes through here: saved shortly after, and
    /// shown in the room at once when it touches the live cue.
    /// `byHand` false is Prism's own change (Screens' background put into a
    /// cue), which mustn't count as a colour the operator picked.
    private func edit(byHand: Bool = true, _ change: (inout Show) -> Void) {
        var next = show
        change(&next)
        guard next != show else { return }
        // A colour picked for a matching cue stays picked.
        if byHand { next = ScreensFollower.keepingHandColours(from: show, to: next, rig: rig) }
        let liveBefore = show.cue(liveCueID)
        show = next
        if let live = show.cue(liveCueID), live != liveBefore {
            if let liveBefore {
                let following = followingCueID == live.id
                switch ScreensFollower.change(editing: liveBefore, to: live, rig: rig, following: following) {
                case .start:
                    matchScreensBackground(for: live.id)
                case .stop:
                    stopFollowingScreens()
                    screensColor = nil
                    watchScreensSlide(for: live.id)
                case .none:
                    break
                }
            }
            if let look = liveLook { engine.update(look) }
        }
        scheduleSave()
    }

    func update(_ cue: Cue) { edit { $0.replace(cue) } }

    func rename(_ id: String, to name: String) { edit { $0.rename(id, to: name) } }

    func clearNote(of id: String) {
        edit { show in
            guard var cue = show.cue(id) else { return }
            cue.note = nil
            show.replace(cue)
        }
    }

    /// Starts from the selected cue's look, usually the nearest thing to
    /// what's wanted.
    func addCue() {
        var added: Cue?
        edit { added = $0.addCue(basedOn: $0.cue(selectedCueID)) }
        selectedCueID = added?.id ?? selectedCueID
    }

    func duplicate(_ id: String) {
        var copy: Cue?
        edit { copy = $0.duplicate(id) }
        if let copy { selectedCueID = copy.id }
    }

    /// The live cue stays: deleting it would leave the room on a look no
    /// longer in the list. Blackout stays for the Blackout button.
    func canDelete(_ id: String) -> Bool {
        id != liveCueID && id != blackoutCue?.id && show.cues.count > 1
    }

    func delete(_ id: String) {
        guard canDelete(id) else { return }
        if learningCueID == id { learningCueID = nil }
        let index = show.cues.firstIndex { $0.id == id }
        edit { $0.delete(id) }
        if selectedCueID == id, let index {
            selectedCueID = show.cues[min(index, show.cues.count - 1)].id
        }
        store.removeUnusedImages(keeping: show)
    }

    func move(from source: IndexSet, to destination: Int) {
        edit { $0.cues.move(fromOffsets: source, toOffset: destination) }
    }

    /// Puts the cues back to the ones imported from Lightkey.
    func resetShow() {
        learningCueID = nil
        edit { $0 = .bundledDefault() }
        if cue(selectedCueID) == nil { selectedCueID = show.cues.first?.id }
        store.removeUnusedImages(keeping: show)
    }

    // MARK: Colour helpers

    func setSlimparColor(_ color: LightColor, in cueID: String) {
        edit { $0.setSlimparColor(color, in: cueID, rig: rig) }
    }

    /// A message under the picture box: a file that isn't a picture, or one
    /// that couldn't be read.
    private(set) var pictureMessage: (cueID: String, text: String)?

    /// A picture or video dropped on a cue: its colours go on the cue, the
    /// strongest on every SlimPAR group. Only Songs 1–5 and the countdown
    /// take one; other cues keep the colours set by hand.
    func applyPicture(at url: URL, to cueID: String) async {
        pictureMessage = nil
        guard cue(cueID)?.canMatchScreens == true else { return }
        guard let image = await ImagePalette.picture(at: url) else {
            pictureMessage = (cueID, "Couldn't read “\(url.lastPathComponent)” as a picture or video.")
            return
        }
        let palette = ImagePalette.colors(in: image)
        let stored = try? store.storeImage(image)
        edit { show in
            guard var cue = show.cue(cueID) else { return }
            cue.image = stored
            cue.palette = palette
            show.replace(cue)
            if let first = palette.first { show.setSlimparColor(first, in: cueID, rig: rig) }
        }
        store.removeUnusedImages(keeping: show)
    }

    /// Decoded once per picture, not on every redraw while a slider moves.
    @ObservationIgnored private let thumbnails = NSCache<NSString, NSImage>()

    func thumbnail(_ name: String) -> NSImage? {
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        guard let image = NSImage(contentsOf: store.imageURL(name)) else { return nil }
        thumbnails.setObject(image, forKey: name as NSString)
        return image
    }

    func clearPicture(of cueID: String) {
        edit { show in
            guard var cue = show.cue(cueID) else { return }
            cue.image = nil
            cue.palette = nil
            show.replace(cue)
        }
        store.removeUnusedImages(keeping: show)
    }

    // MARK: Screens

    /// A note that arrived on another channel than the one Prism listens on,
    /// so the window can say so instead of looking like nothing came.
    private(set) var wrongChannel: (channel: Int, at: Date)?

    private func handle(note: Int, channel: Int, source: String) {
        guard MIDINote.accepts(channel: channel, listeningOn: midiChannel == 0 ? nil : midiChannel) else {
            wrongChannel = (channel, Date())
            return
        }
        wrongChannel = nil
        lastNote = (note, source, Date())
        switch show.action(forNote: note, learning: learningCueID, followsScreens: followsScreens) {
        case .learn(let id):
            edit { $0.assign(note: note, to: id) }
            learningCueID = nil
        case .fire(let id):
            // Screens is running: the operator wants the scenes, not the
            // power button.
            showsPower = false
            go(id: id)
        case .ignore:
            if learningCueID != nil { learningCueID = nil }
        }
    }

    // MARK: Screens' background

    /// Screens' Mac and access key, for matching songs to their backgrounds.
    /// A change here reaches the live cue at once: a follower still holding
    /// the old key would keep failing until the next cue.
    var screensHost: String {
        didSet {
            defaults.set(screensHost, forKey: "screensHost")
            if screensHost != oldValue { restartScreens(); checkBackgroundsSoon() }
        }
    }
    var screensPort: Int {
        didSet {
            defaults.set(screensPort, forKey: "screensPort")
            if screensPort != oldValue { restartScreens(); checkBackgroundsSoon() }
        }
    }
    var screensKey: String {
        didSet {
            Keychain.write(screensKey)
            if screensKey != oldValue { restartScreens(); checkBackgroundsSoon() }
        }
    }
    var screensAPI: ScreensAPI { ScreensAPI(host: screensHost, port: screensPort, key: screensKey) }

    /// The colours the live cue's SlimPARs took from Screens, if they did.
    /// They aren't saved into the cue: next week's song has another background.
    private(set) var screensColor: SlimparColors?
    /// The last time matching didn't work, for the editor and Settings.
    private(set) var screensProblem: String?
    /// The follower, or the watch on Screens' slide while a cue that
    /// doesn't match is live.
    @ObservationIgnored private var matchTask: Task<Void, Never>?
    /// Screens' push of each live change and of plan background changes
    /// (ScreensLiveFeed), opened at launch and kept open; a new address or
    /// key opens a new one.
    @ObservationIgnored private var screensFeed: ScreensLiveFeed?

    private func liveFeed(_ api: ScreensAPI) -> ScreensLiveFeed {
        if let screensFeed { return screensFeed }
        let feed = ScreensLiveFeed(api: api)
        Task {
            // A background changed in the plan (or the socket just opened):
            // look at the plan now rather than at the next 15 s check.
            await feed.onPlanChange { Task { @MainActor [weak self] in self?.checkBackgroundsNow() } }
            await feed.start()
        }
        screensFeed = feed
        return feed
    }
    /// The live cue, while its SlimPARs are meant to follow Screens. Set
    /// even when the key is missing, so entering it starts matching.
    @ObservationIgnored private var followingCueID: String?

    /// The live cue as it is in the room: with Screens' colour when matched.
    var liveLook: Cue? {
        guard let live = cue(liveCueID) else { return nil }
        guard let colors = screensColor else { return live }
        return live.withSlimparColors(colors, rig: rig)
    }

    /// What was live in Screens just before the latest cue went up, whether
    /// or not that cue matched. A new cue's note can arrive a moment before
    /// Screens shows the new slide; that old slide's background must not
    /// colour the new cue.
    @ObservationIgnored private var lastScreensSignature: String?
    @ObservationIgnored private var liveSince = Date()

    /// While a cue that matches Screens is live, its SlimPARs follow Screens'
    /// background (see ScreensFollower). Screens' colour, if there is one,
    /// stays up until the follower finds another.
    private func matchScreensBackground(for cueID: String) {
        stopFollowingScreens()
        followingCueID = cueID
        let api = screensAPI
        guard api.isSetUp else {
            screensProblem = "Prism needs Screens' access key to match: Settings › Songs."
            return
        }
        let stale = lastScreensSignature
        let follower = ScreensFollower(api: api, perGroup: slimparColorsPerGroup, feed: liveFeed(api))
        matchTask = Task { @MainActor in
            await follower.run(
                stale: stale,
                stillLive: { [weak self] in self?.liveCueID == cueID },
                followed: { [weak self] in self?.lastScreensSignature = $0 },
                send: { [weak self] event in
                    switch event {
                    case .color(let color): self?.takeScreensColor(color)
                    case .problem(let problem): self?.screensProblem = problem
                    }
                })
        }
    }

    /// Notes Screens' live slide while a cue that doesn't match is up, for
    /// the next cue that does.
    private func watchScreensSlide(for cueID: String) {
        stopFollowingScreens()
        let api = screensAPI
        guard api.isSetUp else { return }
        let follower = ScreensFollower(api: api, perGroup: slimparColorsPerGroup, feed: liveFeed(api))
        matchTask = Task { @MainActor in
            await follower.watch(
                stillLive: { [weak self] in self?.liveCueID == cueID },
                followed: { [weak self] in self?.lastScreensSignature = $0 })
        }
    }

    private func stopFollowingScreens() {
        matchTask?.cancel()
        matchTask = nil
        followingCueID = nil
    }

    /// With a new Screens address or key: the live cue carries on as it
    /// was (following, or a colour picked by hand), through the new one.
    private func restartScreens() {
        if let old = screensFeed { Task { await old.stop() } }
        screensFeed = nil
        if screensAPI.isSetUp { _ = liveFeed(screensAPI) }
        guard let id = liveCueID, cue(id) != nil else { return }
        if followingCueID == id {
            matchScreensBackground(for: id)
        } else {
            watchScreensSlide(for: id)
        }
    }

    /// A dark or black-and-white background leaves the cue's own colour up,
    /// rather than turning the SlimPARs white. A new colour joins the cue's
    /// fade if it's still running, and otherwise eases in.
    private func takeScreensColor(_ colors: SlimparColors?) {
        guard colors != screensColor else { return }
        screensColor = colors
        guard let look = liveLook else { return }
        let remaining = look.fade - Date().timeIntervalSince(liveSince)
        engine.go(look, fade: max(remaining, 1.5))
    }

    /// Writes the matched colours into the cue, for a song that should keep them.
    func keepScreensColor() {
        guard let colors = screensColor, let id = liveCueID else { return }
        edit { show in
            guard let cue = show.cue(id) else { return }
            show.replace(cue.withSlimparColors(colors, rig: rig))
        }
        screensColor = nil
    }

    /// After the colours-per-group switch changes: the songs take their
    /// backgrounds from the plan again (the live one after it's done), and
    /// a live song that's matching re-reads Screens' background now.
    private func recolourFromScreens() {
        defaults.removeObject(forKey: Self.seenBackgroundsKey)
        if let id = followingCueID, id == liveCueID { matchScreensBackground(for: id) }
        checkBackgroundsNow()
    }

    // MARK: Screens' plan

    /// What the last look at Screens' plan found, for Settings and the cue.
    private(set) var backgroundCheck: (at: Date, text: String, ok: Bool)?
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?
    /// Position → the Screens media id its cue last took a colour from.
    private static let seenBackgroundsKey = "screensBackgrounds"

    /// Every minute, and soon after launch or a new Screens address
    /// or key: see ScreensBackgroundSync.
    private func startBackgroundChecks(after delay: Double = 5) {
        backgroundTask?.cancel()
        backgroundTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            while !Task.isCancelled {
                await self?.checkBackgrounds()
                try? await Task.sleep(for: .seconds(ScreensBackgroundSync.interval))
            }
        }
    }

    /// Typing a key or address restarts the wait, so the check runs once
    /// typing has stopped rather than on every character.
    private func checkBackgroundsSoon() { startBackgroundChecks(after: 3) }

    /// Settings' Check Now button.
    func checkBackgroundsNow() { startBackgroundChecks(after: 0) }

    private func checkBackgrounds() async {
        let api = screensAPI
        guard api.isSetUp else {
            backgroundCheck = (Date(), "Needs Screens' access key.", false)
            return
        }
        let wanted = Set(show.cues.filter(\.followsScreensBackground).compactMap(\.screensPosition))
        guard !wanted.isEmpty else {
            backgroundCheck = (Date(), "No cue matches Screens' background.", true)
            return
        }
        let seen = defaults.dictionary(forKey: Self.seenBackgroundsKey) as? [String: String] ?? [:]
        switch await ScreensBackgroundSync(api: api, perGroup: slimparColorsPerGroup).check(positions: wanted, seen: seen) {
        case .failure(let failure):
            backgroundCheck = (Date(), failure.message, false)
        case .success(let result):
            var changed: [String] = []
            var held: [String] = []
            var unreadable = 0
            var nowSeen = seen
            for update in result.updates {
                switch takeBackground(update) {
                case .taken(let names): changed += names; nowSeen[update.position] = update.mediaID
                case .live(let names): held += names
                case .none: nowSeen[update.position] = update.mediaID
                case .unreadable: unreadable += 1
                }
            }
            defaults.set(nowSeen, forKey: Self.seenBackgroundsKey)
            let plan = result.planName.map { "“\($0)”" } ?? "Screens' plan"
            var text = changed.isEmpty
                ? "\(plan): no background changes."
                : "\(plan): \(changed.joined(separator: ", ")) now \(changed.count == 1 ? "matches its" : "match their") new background."
            if !held.isEmpty {
                text += " \(held.joined(separator: ", ")) is live; it changes after it's done."
            }
            let failed = result.failed.count + unreadable
            if failed > 0 {
                text += " Couldn't get the background for \(failed == 1 ? "one cue" : "\(failed) cues"); trying again in a minute."
            }
            backgroundCheck = (Date(), text, failed == 0)
        }
    }

    private enum Taken { case taken([String]), live([String]), none, unreadable }

    /// Puts a new background into each cue on its position: the picture,
    /// its colours and, unless it's dark, its colour on the SlimPARs. The
    /// live cue is left until it's done, so nothing changes in the room
    /// mid-song: Screens' follower has the live one, and this cue gets the
    /// colour on the next check.
    private func takeBackground(_ update: ScreensBackgroundSync.Update) -> Taken {
        let cues = show.cues.filter { $0.screensPosition == update.position && $0.followsScreensBackground }
        guard !cues.isEmpty else { return .none }
        if cues.contains(where: { $0.id == liveCueID }) { return .live(cues.map(\.displayName)) }
        guard case .success(let image) = ScreensAPI.image(from: update.jpeg) else { return .unreadable }
        let stored = try? store.storeImage(image)
        let palette = ImagePalette.colors(in: image)
        edit(byHand: false) { show in
            for cue in cues {
                guard var edited = show.cue(cue.id) else { continue }
                edited.image = stored ?? edited.image
                edited.palette = palette
                if let colors = update.color { edited = edited.withSlimparColors(colors, rig: rig) }
                show.replace(edited)
            }
        }
        store.removeUnusedImages(keeping: show)
        return .taken(cues.map(\.displayName))
    }

    // MARK: Claude

    /// On: Claude can run Prism over the network with the key, through the
    /// MCP tools in PrismTools. Off by default; Settings › Claude turns it on.
    var claudeEnabled: Bool { didSet { defaults.set(claudeEnabled, forKey: "claude"); applyClaude() } }
    private(set) var claudeKey: String
    private(set) var claudeState = "Off"
    private(set) var claudePort = MCPHost.defaultPort
    @ObservationIgnored private var mcpHost: MCPHost?

    /// Where Claude reaches Prism: this Mac's Bonjour name, which survives
    /// the router handing out a new address.
    var claudeURL: String {
        let name = SCDynamicStoreCopyLocalHostName(nil).map { "\($0 as String).local" }
            ?? networks.first?.address ?? "127.0.0.1"
        return "http://\(name):\(claudePort)/mcp"
    }

    /// Pasted into Terminal on the Mac with Claude Code. --scope user makes
    /// Prism available in every folder, not just the one it was run in.
    var claudeSetupCommand: String {
        "claude mcp add --scope user --transport http prism \(claudeURL) --header \"Authorization: Bearer \(claudeKey)\""
    }

    /// The old key stops working at once.
    func newClaudeKey() {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        claudeKey = "prism_" + Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        Keychain.write(claudeKey, service: Keychain.claude)
        mcpHost?.setKey(claudeKey)
    }

    private func applyClaude() {
        guard claudeEnabled else {
            mcpHost?.stop()
            claudeState = "Off"
            return
        }
        if claudeKey.isEmpty { newClaudeKey() }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let host = mcpHost ?? MCPHost(server: PrismTools.server(control: self, version: version), key: claudeKey)
        mcpHost = host
        host.setKey(claudeKey)
        claudeState = "Starting…"
        host.start(port: claudePort) { [weak self] state in
            Task { @MainActor in
                guard let self, self.claudeEnabled else { return }
                self.claudeState = switch state {
                case .ready(let port): "Listening on port \(port)"
                case .failed(let message): message
                }
            }
        }
    }

    // MARK: Network

    var activeNetworks: [NetworkInterface] {
        networkChoice == "all" ? networks : networks.filter { $0.name == networkChoice }
    }

    private func applyNetwork() {
        networks = NetworkInterface.all()
        let unicast = unicastText.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        sender.configure(interfaces: activeNetworks, unicastAddresses: unicast)
        monitor.start(interfaces: activeNetworks)
    }

    /// A cable plugged in after launch, or Wi-Fi joining late, picks up
    /// within a few seconds without a restart.
    private func watchNetworks() {
        Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                if NetworkInterface.all() != self.networks { self.applyNetwork() }
            }
        }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        do {
            let onDesktop = try store.save(show)
            lastSaved = Date()
            saveError = onDesktop ? nil
                : "Saved, but not to the Desktop. Allow Prism in System Settings › Privacy & Security › Files and Folders."
        } catch {
            saveError = "Couldn't save the show: \(error.localizedDescription)"
        }
    }
}

/// Claude's tools work through these, the same paths as the window.
extension AppModel: PrismControl {
    func status() -> PrismStatus {
        PrismStatus(
            midiInputs: midiStatus.connected,
            otherSourcesSending: otherSources.map(\.name),
            networks: activeNetworks.map { "\($0.name) \($0.address)" },
            screensColor: screensColor?.summary,
            screensProblem: screensProblem)
    }

    func go(cueID: String, fade: Double?) {
        if let cue = cue(cueID) { go(cue, fade: fade) }
    }

    func editShow(_ change: (inout Show) -> Void) { edit(change) }

    func deleteCue(_ id: String) -> Bool {
        delete(id)
        return cue(id) == nil
    }
}
