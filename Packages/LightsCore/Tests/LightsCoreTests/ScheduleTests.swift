import Foundation
import Testing
@testable import LightsCore

struct ScheduleTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // Weekdays on at 8:00 AM, off at 5:00 PM.
    let on = Schedule.Weekly(id: "on", weekdays: [2, 3, 4, 5, 6], hour: 8, minute: 0, cueID: "office")
    let off = Schedule.Weekly(id: "off", weekdays: [2, 3, 4, 5, 6], hour: 17, minute: 0, cueID: Cue.blackoutID)

    @Test func weeklyFiresOnItsDaysOnly() {
        let schedule = Schedule(weekly: [on, off])
        // Mon Dec 7 to Sun Dec 13, 2026.
        let all = schedule.occurrences(after: date(2026, 12, 7), through: date(2026, 12, 14), calendar: calendar)
        #expect(all.count == 10)
        #expect(all.first == .init(at: date(2026, 12, 7, 8), cueID: "office", entryID: "on", isOneTime: false))
        #expect(all.last?.at == date(2026, 12, 11, 17))
        #expect(!all.contains { calendar.isDateInWeekend($0.at) })
    }

    @Test func dueIsTheLatestChangeSinceTheLastCheck() {
        let schedule = Schedule(weekly: [on, off])
        #expect(schedule.due(since: date(2026, 12, 8, 16, 59), now: date(2026, 12, 8, 17, 0), calendar: calendar)?.cueID == "blackout")
        #expect(schedule.due(since: date(2026, 12, 8, 17, 0), now: date(2026, 12, 8, 17, 1), calendar: calendar) == nil)
        // Asleep all day: nothing from hours ago is replayed.
        #expect(schedule.due(since: date(2026, 12, 8, 7), now: date(2026, 12, 8, 18), calendar: calendar) == nil)
        // Back four minutes late: the change still happens.
        #expect(schedule.due(since: date(2026, 12, 8, 16, 50), now: date(2026, 12, 8, 17, 4), calendar: calendar)?.cueID == "blackout")
    }

    @Test func aOneTimeEntryTakesTheDayOver() {
        // Christmas Eve, Thursday: on at 3 PM, and no 5 PM blackout.
        let eve = Schedule.OneTime(id: "eve", at: date(2026, 12, 24, 15), cueID: "walkIn")
        let schedule = Schedule(weekly: [on, off], oneTime: [eve])
        let day = schedule.occurrences(after: date(2026, 12, 24), through: date(2026, 12, 25), calendar: calendar)
        #expect(day.map(\.entryID) == ["eve"])
        // The day after runs as usual.
        let friday = schedule.occurrences(after: date(2026, 12, 25), through: date(2026, 12, 26), calendar: calendar)
        #expect(friday.map(\.entryID) == ["on", "off"])
    }

    @Test func aOneTimeEntryCanKeepTheWeeklyOnes() {
        let extra = Schedule.OneTime(id: "extra", at: date(2026, 12, 10, 19), cueID: "walkIn", replacesWeekly: false)
        let schedule = Schedule(weekly: [on, off], oneTime: [extra])
        let day = schedule.occurrences(after: date(2026, 12, 10), through: date(2026, 12, 11), calendar: calendar)
        #expect(day.map(\.entryID) == ["on", "off", "extra"])
    }

    @Test func aDayOffChangesNothingButSkipsTheWeekly() {
        let holiday = Schedule.OneTime(id: "holiday", at: date(2026, 12, 25, 0, 1), cueID: nil)
        let schedule = Schedule(weekly: [on, off], oneTime: [holiday])
        #expect(schedule.due(since: date(2026, 12, 25, 7, 59), now: date(2026, 12, 25, 8), calendar: calendar) == nil)
        #expect(schedule.due(since: date(2026, 12, 25), now: date(2026, 12, 25, 0, 2), calendar: calendar) == nil)
        #expect(schedule.next(after: date(2026, 12, 24, 18), calendar: calendar)?.at == date(2026, 12, 28, 8))
    }

    @Test func oneTimeWinsAtTheSameMinute() {
        let late = Schedule.OneTime(id: "late", at: date(2026, 12, 9, 17), cueID: "walkIn", replacesWeekly: false)
        let schedule = Schedule(weekly: [on, off], oneTime: [late])
        #expect(schedule.due(since: date(2026, 12, 9, 16, 59), now: date(2026, 12, 9, 17), calendar: calendar)?.cueID == "walkIn")
    }

    @Test func offOrSwitchedOffEntriesDontFire() {
        var muted = off
        muted.isOn = false
        #expect(Schedule(weekly: [on, muted]).occurrences(after: date(2026, 12, 7), through: date(2026, 12, 8), calendar: calendar).map(\.entryID) == ["on"])
        let paused = Schedule(isOn: false, weekly: [on, off])
        #expect(paused.due(since: date(2026, 12, 8, 16, 59), now: date(2026, 12, 8, 17), calendar: calendar) == nil)
        #expect(paused.next(after: date(2026, 12, 8), calendar: calendar) == nil)
    }

    @Test func nextFindsAFarOneTimeEntry() {
        let easter = Schedule.OneTime(id: "easter", at: date(2027, 3, 28, 6), cueID: "walkIn")
        let schedule = Schedule(oneTime: [easter])
        #expect(schedule.next(after: date(2026, 12, 8), calendar: calendar)?.entryID == "easter")
    }

    @Test func springForwardMovesToATimeThatExists() {
        // March 14, 2027: 2:00–3:00 AM doesn't happen in New York.
        let early = Schedule.Weekly(id: "early", weekdays: [1], hour: 2, minute: 30, cueID: "walkIn")
        let all = Schedule(weekly: [early]).occurrences(after: date(2027, 3, 14), through: date(2027, 3, 15), calendar: calendar)
        #expect(all.count == 1)
        #expect(calendar.component(.hour, from: all[0].at) == 3)
    }

    @Test func theChurchWeek() {
        let week = Schedule.churchDefault.occurrences(after: date(2026, 12, 6), through: date(2026, 12, 13), calendar: calendar)
        let lines = week.map { "\(calendar.component(.weekday, from: $0.at)) \(calendar.component(.hour, from: $0.at)) \($0.cueID!)" }
        #expect(lines == ["1 6 walkIn", "1 14 blackout",
                          "2 8 walkIn", "2 16 blackout", "3 8 walkIn", "3 16 blackout",
                          "4 8 walkIn", "4 22 blackout", "5 8 walkIn", "5 16 blackout"])
    }

    @Test func nextOffAndNextOn() {
        let schedule = Schedule.churchDefault
        // Tuesday evening, lights put on by hand: nothing turns them off
        // until Wednesday 10 PM; they'd come on by themselves at 8 AM.
        let evening = date(2026, 12, 8, 19)
        #expect(schedule.next(after: evening, calendar: calendar) { $0 == Cue.blackoutID }?.at == date(2026, 12, 9, 22))
        #expect(schedule.next(after: evening, calendar: calendar) { $0 != Cue.blackoutID }?.at == date(2026, 12, 9, 8))
    }

    @Test func openingLateMakesTheMissedChange() {
        let schedule = Schedule.churchDefault
        // Walk-in went up Sunday; Prism opens Tuesday 4:20 PM: the 4 PM off.
        let missed = schedule.catchUp(liveSince: date(2026, 12, 6, 9), now: date(2026, 12, 8, 16, 20), calendar: calendar)
        #expect(missed?.cueID == Cue.blackoutID)
        #expect(missed?.at == date(2026, 12, 8, 16))
        // No time saved for the scene (an older Prism): the same.
        #expect(schedule.catchUp(liveSince: nil, now: date(2026, 12, 8, 16, 20), calendar: calendar)?.at == date(2026, 12, 8, 16))
    }

    @Test func aSceneAfterTheLastChangeStays() {
        // Turned on by hand at 7 PM Tuesday; Prism restarts at 9 PM.
        let schedule = Schedule.churchDefault
        #expect(schedule.catchUp(liveSince: date(2026, 12, 8, 19), now: date(2026, 12, 8, 21), calendar: calendar) == nil)
    }

    @Test func neverDuringAService() {
        let schedule = Schedule.churchDefault
        // Wednesday 7 PM, students: no change is made.
        #expect(schedule.isDuringService(date(2026, 12, 9, 19), calendar: calendar))
        #expect(schedule.catchUp(liveSince: date(2026, 12, 9, 9), now: date(2026, 12, 9, 19), calendar: calendar) == nil)
        // Sunday 10 AM.
        #expect(schedule.catchUp(liveSince: date(2026, 12, 12, 9), now: date(2026, 12, 13, 10), calendar: calendar) == nil)
        // Wednesday 10:30 PM, after the 10 PM off: it's made.
        #expect(schedule.catchUp(liveSince: date(2026, 12, 9, 9), now: date(2026, 12, 9, 22, 30), calendar: calendar)?.cueID == Cue.blackoutID)
        // Saturday, no service.
        #expect(!schedule.isDuringService(date(2026, 12, 12, 10), calendar: calendar))
    }

    @Test func notFurtherBackThanAWeek() {
        let schedule = Schedule(weekly: [.init(id: "x", weekdays: [7], hour: 10, minute: 0, cueID: "walkIn")])
        #expect(schedule.catchUp(liveSince: nil, now: date(2026, 12, 18, 10), calendar: calendar)?.at == date(2026, 12, 12, 10))
        let paused = Schedule(isOn: false, weekly: schedule.weekly)
        #expect(paused.catchUp(liveSince: nil, now: date(2026, 12, 18, 10), calendar: calendar) == nil)
    }

    @Test func oldOneTimeEntriesArePruned() {
        let old = Schedule.OneTime(id: "old", at: date(2026, 12, 1, 9), cueID: "walkIn")
        let yesterday = Schedule.OneTime(id: "yesterday", at: date(2026, 12, 7, 9), cueID: "walkIn")
        let pruned = Schedule(oneTime: [old, yesterday]).pruned(now: date(2026, 12, 8, 10), calendar: calendar)
        #expect(pruned.oneTime.map(\.id) == ["yesterday"])
    }

    @Test func roundTripsAndReadsOlderFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ScheduleStore(folder: folder)
        #expect(store.load() == .churchDefault)
        let schedule = Schedule(weekly: [on, off], oneTime: [.init(id: "x", at: date(2026, 12, 24, 15), cueID: nil)])
        try store.save(schedule)
        #expect(store.load() == schedule)
        // Missing fields take their defaults.
        try Data(#"{"weekly":[{"weekdays":[1,9],"hour":30,"cueID":"walkIn"}]}"#.utf8).write(to: store.url)
        let read = store.load()
        #expect(read.isOn && read.waitsForScreens)
        #expect(read.weekly.first?.weekdays == [1])
        #expect(read.weekly.first?.hour == 23)
    }
}
