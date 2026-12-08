import Foundation
import LightsCore

/// Lights on and off by the clock (the Schedule sheet). Prism checks every
/// 15 seconds and puts up the scene that fell due, as a click on it would.
extension AppModel {
    private static let checkedKey = "scheduleChecked"

    func startSchedule() {
        // From when Prism last checked, so a restart at 4:58 still turns
        // the lights off at 5:00, and one at 5:03 does too (up to ten
        // minutes back).
        scheduleChecked = defaults.object(forKey: Self.checkedKey) as? Date ?? Date()
        checkSchedule()
        Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self else { return }
                self.checkSchedule()
            }
        }
    }

    func checkSchedule(now: Date = Date()) {
        let since = scheduleChecked
        scheduleChecked = now
        defaults.set(now, forKey: Self.checkedKey)
        if let due = schedule.due(since: since, now: now) {
            // A newer change replaces one still waiting for Screens.
            scheduleWaiting = due
        }
        scheduleNext = schedule.next(after: now)
        guard let waiting = scheduleWaiting, !screensIsBusy(now: now) else { return }
        scheduleWaiting = nil
        fire(waiting)
    }

    /// Screens sent a cue in the last quarter hour: a service or a
    /// rehearsal is on.
    func screensIsBusy(now: Date = Date()) -> Bool {
        guard schedule.waitsForScreens, let last = lastNote?.at else { return false }
        return now.timeIntervalSince(last) < Schedule.quietMinutes * 60
    }

    /// A change made at launch that fell due while Prism was closed. The
    /// clock check starts from now, so it isn't made twice.
    func noteCaughtUp(_ missed: Schedule.Occurrence) {
        scheduleLast = (Date(), "\(sceneName(missed.cueID)), due \(Self.when(missed.at)), made when Prism opened")
        scheduleChecked = Date()
        defaults.set(scheduleChecked, forKey: Self.checkedKey)
    }

    func runWaitingNow() {
        guard let waiting = scheduleWaiting else { return }
        scheduleWaiting = nil
        fire(waiting)
    }

    func skipWaiting() {
        guard let waiting = scheduleWaiting else { return }
        scheduleWaiting = nil
        scheduleLast = (Date(), "Skipped \(sceneName(waiting.cueID)) (\(Self.when(waiting.at)))")
    }

    private func fire(_ occurrence: Schedule.Occurrence) {
        guard let id = occurrence.cueID else { return }
        guard let cue = cue(id) else {
            scheduleLast = (Date(), "Nothing changed at \(Self.when(occurrence.at)): its scene was deleted")
            return
        }
        go(cue)
        let late = Date().timeIntervalSince(occurrence.at) > 90
        scheduleLast = (Date(), "\(cue.displayName), \(late ? "due " : "")\(Self.when(occurrence.at))")
    }

    /// Every edit to the schedule: saved at once (a small file), and a
    /// waiting change dropped if its entry is gone or turned off.
    func updateSchedule(_ change: (inout Schedule) -> Void) {
        var next = schedule
        change(&next)
        guard next != schedule else { return }
        schedule = next
        do {
            try scheduleStore.save(schedule)
            scheduleError = nil
        } catch {
            scheduleError = "Couldn't save the schedule: \(error.localizedDescription)"
        }
        if let waiting = scheduleWaiting, !schedule.isOn || !schedule.has(entryID: waiting.entryID) {
            scheduleWaiting = nil
        }
        scheduleNext = schedule.next(after: Date())
    }

    func sceneName(_ id: String?) -> String {
        guard let id else { return "No change" }
        return cue(id)?.displayName ?? "A deleted scene"
    }

    /// "5:00 PM" today, "Thu 5:00 PM" this week, "Dec 24, 3:00 PM" further.
    static func when(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if calendar.isDateInTomorrow(date) { return "tomorrow \(time)" }
        if calendar.isDateInYesterday(date) { return "yesterday \(time)" }
        if abs(date.timeIntervalSince(now)) < 6 * 86400 {
            return date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
        }
        return date.formatted(.dateTime.month(.abbreviated).day()) + ", " + time
    }
}

extension Schedule {
    func has(entryID: String) -> Bool {
        weekly.contains { $0.id == entryID && $0.isOn } || oneTime.contains { $0.id == entryID && $0.isOn }
    }
}
