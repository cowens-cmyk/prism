import Foundation

/// Lights on and off by the clock: scenes that go up at set times every
/// week, and one-time changes for a date, which can take that day over from
/// the weekly ones. Kept in Schedule.json beside the show, not in Show.json,
/// whose format Screens reads.
public struct Schedule: Codable, Equatable, Sendable {
    /// Off: nothing fires, every entry kept.
    public var isOn: Bool
    /// Off: a change falls due on time even while Screens is running a
    /// service. On (the default): it waits until Screens has been quiet for
    /// `quietMinutes`, so a 12:30 Blackout can't drop a service that runs long.
    public var waitsForScreens: Bool
    public var weekly: [Weekly]
    public var oneTime: [OneTime]
    /// When services run (with the hour before). Prism opening in one of
    /// these never makes a change it missed while closed: it could black
    /// out a service.
    public var services: [ServiceTime]

    public static let quietMinutes = 15.0
    /// How far back a change missed while Prism was closed is still made
    /// when it opens.
    public static let catchUpDays = 7

    /// Sundays 5:00 AM–2:00 PM, Wednesdays 5:00–9:00 PM (Hope Students).
    public static let churchServices = [
        ServiceTime(weekday: 1, start: 5 * 60, end: 14 * 60),
        ServiceTime(weekday: 4, start: 17 * 60, end: 21 * 60),
    ]

    /// Hope Church's week, which a Mac without a saved schedule starts from:
    /// Sundays on at 6:00 AM and off at 2:00 PM, Monday to Thursday on at
    /// 8:00 AM and off at 4:00 PM. On is the Walk-in scene.
    public static let churchDefault = Schedule(weekly: [
        Weekly(id: "sunday-on", weekdays: [1], hour: 6, minute: 0, cueID: "walkIn"),
        Weekly(id: "sunday-off", weekdays: [1], hour: 14, minute: 0, cueID: Cue.blackoutID),
        Weekly(id: "weekday-on", weekdays: [2, 3, 4, 5], hour: 8, minute: 0, cueID: "walkIn"),
        Weekly(id: "weekday-off", weekdays: [2, 3, 5], hour: 16, minute: 0, cueID: Cue.blackoutID),
        Weekly(id: "wednesday-off", weekdays: [4], hour: 22, minute: 0, cueID: Cue.blackoutID),
    ])

    public init(isOn: Bool = true, waitsForScreens: Bool = true, weekly: [Weekly] = [], oneTime: [OneTime] = [],
                services: [ServiceTime] = Schedule.churchServices) {
        self.isOn = isOn
        self.waitsForScreens = waitsForScreens
        self.weekly = weekly
        self.oneTime = oneTime
        self.services = services
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
        waitsForScreens = try c.decodeIfPresent(Bool.self, forKey: .waitsForScreens) ?? true
        weekly = (try? c.decodeIfPresent([Weekly].self, forKey: .weekly)) ?? []
        oneTime = (try? c.decodeIfPresent([OneTime].self, forKey: .oneTime)) ?? []
        services = (try? c.decodeIfPresent([ServiceTime].self, forKey: .services)) ?? Schedule.churchServices
    }

    /// A weekday's span of service, in minutes from midnight.
    public struct ServiceTime: Codable, Hashable, Sendable {
        /// 1 Sunday … 7 Saturday.
        public var weekday: Int
        public var start: Int
        public var end: Int

        public init(weekday: Int, start: Int, end: Int) {
            self.weekday = weekday
            self.start = start
            self.end = end
        }
    }

    public func isDuringService(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return services.contains { $0.weekday == parts.weekday && minute >= $0.start && minute < $0.end }
    }

    /// The change Prism missed while it was closed, to make as it opens:
    /// the last one since the saved scene went up (up to a week back), so a
    /// scene put up by hand or by Screens after it stays. Nothing during a
    /// service time, and nothing without a scene to put up.
    public func catchUp(liveSince: Date?, now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard isOn, !isDuringService(now, calendar: calendar) else { return nil }
        let week = calendar.date(byAdding: .day, value: -Self.catchUpDays, to: now) ?? now
        let start = max(liveSince ?? .distantPast, week)
        return occurrences(after: start, through: now, calendar: calendar).last { $0.cueID != nil }
    }

    /// A scene at a time of day on chosen days of the week.
    public struct Weekly: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var isOn: Bool
        /// Calendar weekdays: 1 Sunday … 7 Saturday.
        public var weekdays: Set<Int>
        public var hour: Int
        public var minute: Int
        /// The cue that goes up; "blackout" turns everything off.
        public var cueID: String

        public init(id: String = UUID().uuidString, isOn: Bool = true, weekdays: Set<Int>, hour: Int, minute: Int, cueID: String) {
            self.id = id
            self.isOn = isOn
            self.weekdays = weekdays
            self.hour = hour
            self.minute = minute
            self.cueID = cueID
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
            isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
            weekdays = Set(try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []).filter { (1...7).contains($0) }
            hour = min(max(try c.decodeIfPresent(Int.self, forKey: .hour) ?? 0, 0), 23)
            minute = min(max(try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0, 0), 59)
            cueID = try c.decodeIfPresent(String.self, forKey: .cueID) ?? Cue.blackoutID
        }
    }

    /// A change on one date. By default it takes the day over: the weekly
    /// entries don't fire that day, only the date's own.
    public struct OneTime: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var isOn: Bool
        public var at: Date
        /// nil: no change of scene, only the day taken over (a holiday with
        /// the weekly schedule off).
        public var cueID: String?
        public var replacesWeekly: Bool

        public init(id: String = UUID().uuidString, isOn: Bool = true, at: Date, cueID: String?, replacesWeekly: Bool = true) {
            self.id = id
            self.isOn = isOn
            self.at = at
            self.cueID = cueID
            self.replacesWeekly = replacesWeekly
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
            isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
            at = try c.decode(Date.self, forKey: .at)
            cueID = try c.decodeIfPresent(String.self, forKey: .cueID)
            replacesWeekly = try c.decodeIfPresent(Bool.self, forKey: .replacesWeekly) ?? true
        }
    }

    /// One change falling due.
    public struct Occurrence: Equatable, Sendable {
        public var at: Date
        /// nil: a one-time entry that only takes the day over.
        public var cueID: String?
        public var entryID: String
        public var isOneTime: Bool
    }

    /// The days a one-time entry takes over from the weekly schedule.
    public func takenOverDays(calendar: Calendar) -> Set<Date> {
        Set(oneTime.filter { $0.isOn && $0.replacesWeekly }.map { calendar.startOfDay(for: $0.at) })
    }

    /// Every change after `start` up to and including `end`, in order. At the
    /// same minute a one-time entry comes after a weekly one, so it wins.
    public func occurrences(after start: Date, through end: Date, calendar: Calendar = .current) -> [Occurrence] {
        guard isOn, end > start else { return [] }
        let takenOver = takenOverDays(calendar: calendar)
        var found: [Occurrence] = []
        var day = calendar.startOfDay(for: start)
        while day <= end {
            if !takenOver.contains(day) {
                let weekday = calendar.component(.weekday, from: day)
                for entry in weekly where entry.isOn && entry.weekdays.contains(weekday) {
                    // A time the clocks skip (2:30 on the spring change)
                    // moves to the next that exists.
                    guard let at = calendar.date(bySettingHour: entry.hour, minute: entry.minute, second: 0, of: day),
                          at > start, at <= end else { continue }
                    found.append(Occurrence(at: at, cueID: entry.cueID, entryID: entry.id, isOneTime: false))
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        for entry in oneTime where entry.isOn && entry.at > start && entry.at <= end {
            found.append(Occurrence(at: entry.at, cueID: entry.cueID, entryID: entry.id, isOneTime: true))
        }
        return found.sorted { ($0.at, $0.isOneTime ? 1 : 0) < ($1.at, $1.isOneTime ? 1 : 0) }
    }

    /// The change to make now: the last one that fell due after `last`, and
    /// no further back than `lookback` (a Mac asleep or Prism closed for a
    /// day shouldn't replay yesterday when it comes back). A one-time entry
    /// that only takes the day over changes nothing, so it's passed over.
    public func due(since last: Date, now: Date, lookback: TimeInterval = 600, calendar: Calendar = .current) -> Occurrence? {
        let start = max(last, now.addingTimeInterval(-lookback))
        return occurrences(after: start, through: now, calendar: calendar).last { $0.cueID != nil }
    }

    /// The next change after `now` (that `matches`), for the window to show.
    public func next(after now: Date, calendar: Calendar = .current, where matches: (String) -> Bool = { _ in true }) -> Occurrence? {
        guard isOn else { return nil }
        let week = calendar.date(byAdding: .day, value: 8, to: now) ?? now.addingTimeInterval(8 * 86400)
        if let soon = occurrences(after: now, through: week, calendar: calendar)
            .first(where: { $0.cueID.map(matches) ?? false }) {
            return soon
        }
        return oneTime.filter { $0.isOn && $0.at > week && ($0.cueID.map(matches) ?? false) }.min { $0.at < $1.at }
            .map { Occurrence(at: $0.at, cueID: $0.cueID, entryID: $0.id, isOneTime: true) }
    }

    /// Without one-time entries from before yesterday: they can't fire again.
    public func pruned(now: Date, calendar: Calendar = .current) -> Schedule {
        var copy = self
        let cutoff = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        copy.oneTime.removeAll { $0.at < cutoff }
        return copy
    }
}

extension Cue {
    /// The cue the Blackout button and ⇧⌘B fire.
    public static let blackoutID = "blackout"
}

/// Schedule.json beside the show.
public struct ScheduleStore: Sendable {
    public var url: URL

    public init(folder: URL) {
        url = folder.appendingPathComponent("Schedule.json")
    }

    /// The saved schedule, or the church's week on a Mac without one. A file
    /// that won't read is kept aside rather than overwritten, and the
    /// schedule starts empty: better no change than a guess.
    public func load() -> Schedule {
        guard let data = try? Data(contentsOf: url) else { return .churchDefault }
        if let schedule = try? Self.decoder.decode(Schedule.self, from: data) { return schedule }
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("Schedule-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return Schedule()
    }

    public func save(_ schedule: Schedule) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(schedule).write(to: url, options: .atomic)
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
