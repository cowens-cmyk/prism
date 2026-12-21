import AppKit
import LightsCore
import SwiftUI

struct CueEditorView: View {
    var model: AppModel
    var cue: Cue
    @State private var anchor = WindowAnchor()

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 18) {
                VStack(spacing: 18) {
                    header
                    // Only Songs 1–5 and the countdown take a colour from a
                    // picture (Screens' background or one dropped here).
                    if cue.canMatchScreens {
                        PictureCard(model: model, cue: cue)
                    }
                    ForEach(LightGroup.Section.allCases, id: \.self) { section in
                        GlassCard(title: section.rawValue, systemImage: section.symbol) {
                            VStack(spacing: 0) {
                                let groups = model.rig.groups.filter { $0.section == section }
                                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                                    if index > 0 { Divider().opacity(0.4) }
                                    GroupRow(model: model, cue: cue, group: group)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(WindowAnchorView(anchor: anchor))
        // The window would otherwise open with the name selected for typing.
        // At launch the window isn't key yet, so this waits a moment. Only
        // this editor's own window: the editor is rebuilt whenever a cue goes
        // up, and taking focus from Settings or a colour box would cut off
        // what someone is typing there (a node address, half entered).
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                guard let window = anchor.view?.window, window.firstResponder is NSTextView else { return }
                window.makeFirstResponder(nil)
            }
        }
    }

    private var isLive: Bool { model.liveCueID == cue.id }

    private var header: some View {
        GlassCard(tint: isLive ? Theme.live : nil) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Name", text: Binding(
                            get: { model.cue(cue.id)?.name ?? cue.name },
                            set: { model.rename(cue.id, to: $0) }))
                        .textFieldStyle(.plain)
                        .labelsHidden()
                        .focusEffectDisabled()
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        ColorStrip(colors: cue.colors(in: model.rig), height: 6)
                            .frame(maxWidth: 260)
                    }
                    Spacer(minLength: 12)
                    if isLive { LiveTag(large: true) }
                    Button {
                        model.go(cue)
                    } label: {
                        Label("Go", systemImage: "play.fill")
                            .font(.title3.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(isLive ? Theme.live : Theme.accent)
                    .controlSize(.large)
                    .help("Fade to this cue (⌘↩)")
                }
                if isLive {
                    Text("In the room now. Changes here show at once.")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Theme.live)
                } else {
                    // Otherwise moving a slider here and seeing nothing in the
                    // room looks like a fault.
                    HStack(spacing: 8) {
                        Text("Not live. Changes show in the room after Go.")
                            .foregroundStyle(.secondary)
                        if let live = model.cue(model.liveCueID) {
                            Text("Live now:")
                                .foregroundStyle(.secondary)
                            Button(live.displayName) { model.selectedCueID = live.id }
                                .buttonStyle(.link)
                                .foregroundStyle(Theme.live)
                                .help("Show the live cue")
                        }
                    }
                    .font(.callout)
                }
                Divider().opacity(0.4)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 28) {
                        fade
                        Spacer(minLength: 0)
                        ScreensControl(model: model, cue: cue)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        fade
                        ScreensControl(model: model, cue: cue)
                    }
                }
            }
        }
    }

    private var fade: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .foregroundStyle(.secondary)
            Text("Fade")
            Slider(value: binding(\.fade), in: 0...20, step: 0.5)
                .frame(width: 170)
            Text(cue.fade == 0 ? "Instant" : String(format: "%.1f s", cue.fade))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .leading)
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<Cue, Value>) -> Binding<Value> {
        Binding {
            model.cue(cue.id)?[keyPath: path] ?? cue[keyPath: path]
        } set: { value in
            guard var current = model.cue(cue.id) else { return }
            current[keyPath: path] = value
            model.update(current)
        }
    }
}

extension LightGroup.Section {
    var symbol: String {
        switch self {
        case .slimpars: "light.recessed.3"
        case .stage: "theatermasks"
        case .house: "chandelier"
        }
    }
}

/// Which Screens position fires the cue, and the note it arrives as.
struct ScreensControl: View {
    var model: AppModel
    var cue: Cue

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle")
                .foregroundStyle(.secondary)
            if model.learningCueID == cue.id {
                Text("Waiting for a note: press Send on this cue's row in Screens.")
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                Button("Cancel") { model.learningCueID = nil }
                    .buttonStyle(.glass)
            } else {
                Text(description)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Button("Learn") { model.learningCueID = cue.id }
                    .buttonStyle(.glass)
                    .help("Set this cue's note from the next one Screens sends")
                if cue.note != nil {
                    Button("Clear") { model.clearNote(of: cue.id) }
                        .buttonStyle(.glass)
                }
            }
        }
    }

    private var description: String {
        guard let note = cue.note else { return "Screens: only by hand" }
        let position = cue.screensPosition.map(ScreensPositions.title) ?? "note"
        return "Screens: \(position), note \(note)"
    }
}

struct PictureCard: View {
    var model: AppModel
    var cue: Cue
    @State private var targeted = false

    var body: some View {
        // Shown only on Songs 1–5 and the countdown; other cues don't take
        // colours from pictures at all.
        GlassCard(title: "Screens' background", systemImage: "play.rectangle.on.rectangle") {
            screensMatch
            Divider().opacity(0.4)
            HStack(alignment: .center, spacing: 18) {
                dropZone
                VStack(alignment: .leading, spacing: 12) {
                    if let palette = cue.palette, !palette.isEmpty {
                        Text("Colours in the picture. Click one to put it on the SlimPARs.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            ForEach(Array(palette.enumerated()), id: \.offset) { _, color in
                                Button {
                                    model.setSlimparColor(color, in: cue.id)
                                } label: {
                                    Orb(color: color, size: 32)
                                }
                                .buttonStyle(.plain)
                                .help(color.hex)
                            }
                        }
                    } else {
                        Text("Screens' background for this cue shows here once Prism has checked the plan. A picture or video dropped here puts its colour on the SlimPARs too.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button("Choose…") { choose() }
                            .buttonStyle(.glass)
                        if cue.image != nil {
                            Button("Remove") { model.clearPicture(of: cue.id) }
                                .buttonStyle(.glass)
                        }
                    }
                    if let message = model.pictureMessage, message.cueID == cue.id {
                        Text(message.text)
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .onDrop(of: PictureDrop.types, isTargeted: $targeted) { providers in
            PictureDrop.load(providers) { url in await model.applyPicture(at: url, to: cue.id) }
        }
    }

    /// Songs follow Screens' background by themselves; this turns it off,
    /// or on for the countdown.
    @ViewBuilder private var screensMatch: some View {
        let follows = model.cue(cue.id)?.followsScreensBackground ?? false
        Toggle(isOn: Binding(
            get: { follows },
            set: { on in
                guard var current = model.cue(cue.id) else { return }
                current.matchesScreens = on
                model.update(current)
            })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Match Screens' background")
                    .font(.body.weight(.medium))
                Text("The SlimPARs take the colour of this item's background in Screens, checked every minute and again when it goes live. A background with more than one colour can give each SlimPAR group its own (Settings › Songs). The levels stay as set here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        if model.liveCueID == cue.id, let colors = model.screensColor {
            HStack(spacing: 10) {
                if colors.isSingle {
                    Orb(color: colors.main, size: 22)
                    Text("Matching Screens now: \(colors.main.hex)")
                        .font(.callout)
                } else {
                    Text("Matching Screens now:")
                        .font(.callout)
                    ForEach([("Screen", SlimparColors.screen), ("Ceiling", SlimparColors.ceiling), ("Floor", SlimparColors.floor)], id: \.1) { name, id in
                        HStack(spacing: 4) {
                            Orb(color: colors.color(for: id), size: 18)
                            Text(name).font(.caption)
                        }
                        .help("\(name) SlimPARs: \(colors.color(for: id).hex)")
                    }
                }
                Spacer()
                Button(colors.isSingle ? "Keep This Colour" : "Keep These Colours") { model.keepScreensColor() }
                    .buttonStyle(.glass)
                    .help("Save it into the cue, so it stays when Screens' background changes")
            }
        } else if follows, !model.screensAPI.isSetUp {
            Label("Needs Screens' access key: Prism › Settings › Songs.", systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
        } else if follows, model.liveCueID == cue.id, let problem = model.screensProblem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
        } else if follows, let check = model.backgroundCheck {
            Label(
                "Plan checked \(check.at.formatted(date: .omitted, time: .shortened)). \(check.text)",
                systemImage: check.ok ? "checkmark.circle" : "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(check.ok ? Color.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var dropZone: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        return ZStack {
            if let name = cue.image, let image = model.thumbnail(name) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipShape(shape)
            } else {
                shape.fill(.white.opacity(0.04))
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.title)
                    Text("Drop here")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)
            }
            shape.strokeBorder(
                targeted
                    ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(Color.white.opacity(cue.image == nil ? 0.22 : 0.12)),
                style: StrokeStyle(lineWidth: targeted ? 2.5 : 1.2, dash: cue.image == nil && !targeted ? [6, 5] : []))
        }
        .frame(width: 208, height: 117)
        .scaleEffect(targeted ? 1.03 : 1)
        .animation(.spring(duration: 0.25), value: targeted)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.applyPicture(at: url, to: cue.id) }
    }
}

struct GroupRow: View {
    var model: AppModel
    var cue: Cue
    var group: LightGroup

    var body: some View {
        let look = cue.look(for: group)
        let shown = look.color ?? Theme.tungsten
        HStack(spacing: 14) {
            if group.hasColor {
                ColorButton(
                    color: shown, level: look.level,
                    showsAllSlimpars: group.isSlimpar,
                    set: { color in set { $0.color = color } },
                    setAllSlimpars: { color in model.setSlimparColor(color, in: cue.id) })
            } else {
                Orb(color: group.fixedColor ?? Theme.tungsten, level: look.level, size: 30)
                    .frame(width: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .fixedSize()
                Text(subtitle(look))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Image(systemName: "sun.min")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Slider(value: Binding(
                get: { model.cue(cue.id).map { $0.look(for: group).level } ?? look.level },
                set: { level in set { $0.level = (level * 100).rounded() / 100 } }),
                in: 0...1)
                .tint(Color(shown))
                .frame(minWidth: 140, maxWidth: 240)
            Image(systemName: "sun.max.fill")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text("\(Int((look.level * 100).rounded()))%")
                .font(.body.monospacedDigit().weight(.medium))
                .foregroundStyle(look.level > 0 ? .primary : .secondary)
                .frame(width: 46, alignment: .trailing)
        }
        .padding(.vertical, 10)
    }

    private func subtitle(_ look: GroupLook) -> String {
        let count = group.fixtures.filter { $0 != "FX1" }.count
        let lights = count == 1 ? "1 light" : "\(count) lights"
        if group.fixedColor != nil { return "\(lights) · always warm white" }
        guard let color = look.color else { return lights }
        return "\(lights) · \(Swatch.all.first { $0.color == color }?.name ?? color.hex)"
    }

    private func set(_ change: (inout GroupLook) -> Void) {
        guard var current = model.cue(cue.id) else { return }
        var look = current.look(for: self.group)
        change(&look)
        current.set(look, for: self.group)
        model.update(current)
    }
}

/// Finds the window a SwiftUI view is in.
final class WindowAnchor {
    weak var view: NSView?
}

struct WindowAnchorView: NSViewRepresentable {
    let anchor: WindowAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
