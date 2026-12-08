import LightsCore
import SwiftUI

/// Lights on and off by the clock: weekly times, and one-time changes for a
/// date that take that day over. A sheet on the main window, so it opens on
/// Prism's display.
struct ScheduleView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                status
                weekly
                oneTime
                services
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                if let error = model.scheduleError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 760, height: 680)
        .background(AmbientBackground(glows: model.ambientGlows, fade: model.ambientFade))
        .tint(Theme.accent)
        .preferredColorScheme(model.colorScheme)
        .onAppear {
            // In time order once, on opening; not while editing, where rows
            // would jump away from the pointer.
            model.updateSchedule {
                $0.weekly.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
                $0.oneTime.sort { $0.at < $1.at }
            }
        }
    }

    // MARK: Sections

    private var status: some View {
        Section {
            Toggle("Run the schedule", isOn: binding(\.isOn))
            if let waiting = model.scheduleWaiting {
                HStack {
                    Label("Waiting for Screens to finish: \(model.sceneName(waiting.cueID)), due \(AppModel.when(waiting.at))",
                          systemImage: "hourglass")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Go Now") { model.runWaitingNow() }
                    Button("Skip") { model.skipWaiting() }
                }
            }
            if model.schedule.isOn {
                LabeledContent("Next") {
                    if let next = model.scheduleNext {
                        Text("\(model.sceneName(next.cueID)), \(AppModel.when(next.at))")
                    } else {
                        Text("Nothing scheduled").foregroundStyle(.secondary)
                    }
                }
            }
            if let last = model.scheduleLast {
                LabeledContent("Last") { Text(last.text).foregroundStyle(.secondary) }
            }
        } footer: {
            Text("Prism puts up the scene at that time, as a click on it would. Blackout turns everything off. Prism has to be open. When it opens, it makes the last change it missed while closed (up to a week back), unless a scene was put up after it, and never during service times: Sundays 5 AM–2 PM, Wednesdays 5–9 PM.")
                .foregroundStyle(.secondary)
        }
    }

    private var weekly: some View {
        Section {
            if model.schedule.weekly.isEmpty {
                Text("No weekly times yet.").foregroundStyle(.secondary)
            }
            ForEach(model.schedule.weekly) { entry in
                WeeklyRow(model: model, entry: entry)
            }
            Button {
                model.updateSchedule {
                    $0.weekly.append(.init(weekdays: [2, 3, 4, 5, 6], hour: 9, minute: 0, cueID: defaultCueID))
                }
            } label: {
                Label("Add a Weekly Time", systemImage: "plus")
            }
        } header: {
            Text("Every week")
        }
    }

    private var oneTime: some View {
        Section {
            if model.schedule.oneTime.isEmpty {
                Text("No dates yet.").foregroundStyle(.secondary)
            }
            ForEach(model.schedule.oneTime) { entry in
                OneTimeRow(model: model, entry: entry)
            }
            Button {
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                let at = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
                model.updateSchedule { $0.oneTime.append(.init(at: at, cueID: defaultCueID)) }
            } label: {
                Label("Add a Date", systemImage: "plus")
            }
        } header: {
            Text("One time")
        } footer: {
            Text("“Replaces the weekly times” (on by default): none of the weekly times run that day, only the date’s own. Choose “No change” to just switch the weekly times off for a day, like a holiday. Dates are removed the day after they pass.")
                .foregroundStyle(.secondary)
        }
    }

    private var services: some View {
        Section {
            Toggle("Wait while Screens is running", isOn: binding(\.waitsForScreens))
        } footer: {
            Text("On: if Screens has sent a cue in the last \(Int(Schedule.quietMinutes)) minutes, a scheduled change waits until it has been quiet that long, so a service that runs long isn’t blacked out. Off: changes happen on time, whatever is running.")
                .foregroundStyle(.secondary)
        }
    }

    private var defaultCueID: String {
        model.show.cues.first { $0.id != Cue.blackoutID }?.id ?? Cue.blackoutID
    }

    private func binding<T>(_ path: WritableKeyPath<Schedule, T>) -> Binding<T> {
        Binding(get: { model.schedule[keyPath: path] }, set: { value in model.updateSchedule { $0[keyPath: path] = value } })
    }
}

private struct WeeklyRow: View {
    var model: AppModel
    var entry: Schedule.Weekly

    var body: some View {
        HStack(spacing: 14) {
            Toggle("On", isOn: field(\.isOn)).labelsHidden()
                .help("Turn this time off without deleting it")
            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .frame(width: 96)
            DayPicker(days: field(\.weekdays))
            ScenePicker(model: model, selection: Binding(get: { entry.cueID }, set: { id in
                if let id { set { $0.cueID = id } }
            }), allowsNoChange: false)
            Button(role: .destructive) {
                model.updateSchedule { $0.weekly.removeAll { $0.id == entry.id } }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Delete this time")
        }
        .opacity(entry.isOn ? 1 : 0.5)
    }

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: entry.hour, minute: entry.minute, second: 0, of: Date()) ?? Date() },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                set { $0.hour = parts.hour ?? 0; $0.minute = parts.minute ?? 0 }
            })
    }

    private func field<T>(_ path: WritableKeyPath<Schedule.Weekly, T>) -> Binding<T> {
        Binding(get: { entry[keyPath: path] }, set: { value in set { $0[keyPath: path] = value } })
    }

    private func set(_ change: (inout Schedule.Weekly) -> Void) {
        model.updateSchedule { schedule in
            guard let index = schedule.weekly.firstIndex(where: { $0.id == entry.id }) else { return }
            change(&schedule.weekly[index])
        }
    }
}

private struct OneTimeRow: View {
    var model: AppModel
    var entry: Schedule.OneTime

    var body: some View {
        HStack(spacing: 14) {
            Toggle("On", isOn: field(\.isOn)).labelsHidden()
                .help("Turn this date off without deleting it")
            DatePicker("When", selection: field(\.at), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
            ScenePicker(model: model, selection: field(\.cueID), allowsNoChange: true)
            Toggle("Replaces the weekly times", isOn: field(\.replacesWeekly))
                .toggleStyle(.checkbox)
                .help("On: none of the weekly times run that day, only this date’s own.")
            Button(role: .destructive) {
                model.updateSchedule { $0.oneTime.removeAll { $0.id == entry.id } }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Delete this date")
        }
        .opacity(entry.isOn && entry.at > Date() ? 1 : 0.5)
    }

    private func field<T>(_ path: WritableKeyPath<Schedule.OneTime, T>) -> Binding<T> {
        Binding(get: { entry[keyPath: path] }, set: { value in
            model.updateSchedule { schedule in
                guard let index = schedule.oneTime.firstIndex(where: { $0.id == entry.id }) else { return }
                schedule.oneTime[index][keyPath: path] = value
            }
        })
    }
}

/// The show's scenes, Blackout among them; "No change" for a date that only
/// switches the weekly times off.
private struct ScenePicker: View {
    var model: AppModel
    @Binding var selection: String?
    var allowsNoChange: Bool

    var body: some View {
        Picker("Scene", selection: $selection) {
            if allowsNoChange {
                Text("No change").tag(String?.none)
                Divider()
            }
            ForEach(model.show.cues) { cue in
                Text(cue.displayName).tag(Optional(cue.id))
            }
            if let selection, model.cue(selection) == nil {
                Text("A deleted scene").tag(Optional(selection))
            }
        }
        .labelsHidden()
        .frame(minWidth: 150)
    }
}

/// Seven round buttons, Sunday first.
private struct DayPicker: View {
    @Binding var days: Set<Int>
    private let letters = Calendar.current.veryShortWeekdaySymbols
    private let names = Calendar.current.weekdaySymbols

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    if on { days.remove(day) } else { days.insert(day) }
                } label: {
                    Text(letters[day - 1])
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .background(on ? Theme.accent : Color.secondary.opacity(0.18), in: .circle)
                        .foregroundStyle(on ? Color.white : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(names[day - 1])
                .accessibilityLabel(names[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
