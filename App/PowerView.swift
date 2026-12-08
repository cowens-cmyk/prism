import LightsCore
import SwiftUI

/// One big button anyone walking in can use: lights on (the Walk-in scene)
/// or off (Blackout). It covers the window whenever the lights are off;
/// closing it shows the scenes and cues underneath.
struct PowerView: View {
    var model: AppModel
    @State private var confirmOff = false

    var body: some View {
        let on = model.lightsAreOn
        ZStack(alignment: .topTrailing) {
            AmbientBackground(glows: model.ambientGlows, fade: model.ambientFade)
                .overlay(.black.opacity(on ? 0.1 : 0.25))

            VStack(spacing: 28) {
                Spacer()
                Button {
                    if on {
                        // Mid-service, a click by mistake mustn't black the room out.
                        if model.screensIsBusy() { confirmOff = true } else { model.powerOff() }
                    } else {
                        model.powerOn()
                    }
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 110, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.secondary)
                        .frame(width: 260, height: 260)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(on ? Theme.live.opacity(0.55) : .clear).interactive(), in: .circle)
                .overlay(Circle().strokeBorder(on ? Theme.live : Color.secondary.opacity(0.35), lineWidth: 4))
                .shadow(color: on ? Theme.live.opacity(0.5) : .clear, radius: 30)
                .disabled(on ? model.blackoutCue == nil : model.powerOnCue == nil)
                .help(on ? "Turn the lights off" : "Turn the lights on")
                .accessibilityLabel(on ? "Turn the lights off" : "Turn the lights on")
                .animation(.spring(duration: 0.4), value: on)

                VStack(spacing: 8) {
                    Text(on ? "Lights are on" : "Lights are off")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text(subtitle(on: on))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    // Once a minute, so "tomorrow" turns into a time at midnight.
                    TimelineView(.everyMinute) { _ in
                        if let next = nextChange(on: on) {
                            Label(next, systemImage: "calendar.badge.clock")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.top, 6)
                        }
                    }
                    if !model.outputEnabled {
                        Label("Sending to the lights is off in Settings › Lights", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .padding(.top, 6)
                    }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)

            Button {
                model.showsPower = false
            } label: {
                Label("Scenes and Cues", systemImage: "xmark")
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.glass)
            .keyboardShortcut(.cancelAction)
            .help("Close the power button and show every scene (Esc)")
            .padding(20)
        }
        .confirmationDialog("Screens is running. Turn the lights off anyway?", isPresented: $confirmOff) {
            Button("Turn Off", role: .destructive) { model.powerOff() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Screens sent a cue in the last \(Int(Schedule.quietMinutes)) minutes, so a service may be on.")
        }
    }

    private func subtitle(on: Bool) -> String {
        guard on else {
            return model.powerOnCue.map { "Click to turn them on (\($0.displayName))" } ?? "There's no Walk-in scene to turn on"
        }
        return "\(model.cue(model.liveCueID)?.displayName ?? "On") · click to turn them off"
    }

    /// On: when the schedule turns them off. Off: when it turns them on.
    private func nextChange(on: Bool) -> String? {
        let off = Cue.blackoutID
        guard let next = model.schedule.next(after: Date(), where: { on ? $0 == off : $0 != off }) else { return nil }
        let scene = next.cueID == model.powerOnCue?.id || on ? "" : " (\(model.sceneName(next.cueID)))"
        return "Turns \(on ? "off" : "on") by itself \(AppModel.when(next.at))\(scene)"
    }
}

extension AppModel {
    /// On: anything but Blackout is up.
    var lightsAreOn: Bool {
        guard let id = liveCueID, cue(id) != nil else { return false }
        return id != Cue.blackoutID
    }

    /// What On puts up: the Walk-in scene.
    var powerOnCue: Cue? {
        show.cues.first { $0.screensPosition == "walkIn" } ?? cue("walkIn")
    }

    func powerOn() {
        if let cue = powerOnCue { go(cue) }
    }

    func powerOff() {
        if let cue = blackoutCue { go(cue) }
    }
}
