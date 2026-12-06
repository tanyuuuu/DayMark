import EventKit
import Foundation

enum SelfCheck {
    @MainActor
    static func run() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 30))!
        let overnight = Block(title: "Overnight block", start: evening, minutes: 90, reminder: false)
        let nextDay = Day(overnight.end, calendar: calendar)
        precondition(nextDay.end.timeIntervalSince(nextDay.start) == 23 * 3600)
        precondition(nextDay.blocks(in: [overnight]) == [overnight])
        precondition(nextDay.scheduledMinutes([overnight]) == 60)
        precondition(nextDay.fraction(overnight.start) == 0)
        precondition(nextDay.time(from: "2:30am", calendar: calendar) == nil)
        precondition(nextDay.time(from: "12 am", calendar: calendar) == nextDay.start)
        precondition(nextDay.time(from: "9am", calendar: calendar) == nextDay.start.addingTimeInterval(8 * 3600))
        precondition(nextDay.time(from: "6:30 PM", calendar: calendar) == nextDay.time(from: "18:30", calendar: calendar))
        precondition(nextDay.time(from: "18:30", calendar: calendar) == nextDay.start.addingTimeInterval(17.5 * 3600))
        precondition(nextDay.time(from: "24:00", calendar: calendar) == nil)
        precondition(nextDay.time(from: "12:60", calendar: calendar) == nil)
        let dial = CGSize(width: 320, height: 320)
        let ordinaryDay = Day(evening, calendar: calendar)
        precondition(DialSelection.time(at: CGPoint(x: 160, y: 42), size: dial, day: ordinaryDay) == ordinaryDay.start)
        precondition(DialSelection.time(at: CGPoint(x: 280, y: 160), size: dial, day: ordinaryDay) == ordinaryDay.start.addingTimeInterval(6 * 3600))
        precondition(DialSelection.time(at: CGPoint(x: 42, y: 160), size: dial, day: ordinaryDay) == ordinaryDay.start.addingTimeInterval(18 * 3600))
        precondition(DialSelection.time(at: CGPoint(x: 155, y: 42), size: dial, day: ordinaryDay) == ordinaryDay.end.addingTimeInterval(-900))
        precondition(DialSelection.time(at: CGPoint(x: 160, y: 160), size: dial, day: ordinaryDay) == nil)
        let dstNoon = DialSelection.time(at: CGPoint(x: 160, y: 280), size: dial, day: nextDay)
        precondition(dstNoon == nextDay.start.addingTimeInterval(11.5 * 3600))
        let next = Block(title: "Next", start: overnight.end, minutes: 20)
        precondition(!next.overlaps(overnight))
        precondition(CurrentMoment([overnight, next], now: overnight.end).block == next)
        precondition(CurrentMoment([overnight, next], now: overnight.end.addingTimeInterval(-5)).countdown == "00:05")
        precondition(CurrentMoment([next], now: next.start.addingTimeInterval(-61)).countdown == "01:01")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = ScheduleFile(url: directory.appendingPathComponent("schedule.json"))
        let initial = try file.load()
        precondition(initial.isEmpty)
        try file.write([overnight, next])
        let recovered = try file.load()
        precondition(recovered == [overnight, next])
        let alarm = PhoneCalendar.startAlarm()
        precondition(alarm.type == .display && alarm.relativeOffset == 0 && alarm.absoluteDate == nil)
        let phoneNow = overnight.start.addingTimeInterval(-60)
        precondition(PhoneCalendarState.upcoming(recovered, now: phoneNow) == [next])
        precondition(PhoneCalendarState.upcoming(recovered, now: next.start).isEmpty)
        let journal = PhoneCalendarState(calendarID: "fixture", dates: [next.start, overnight.start])
        let encoded = try JSONEncoder().encode(journal)
        let decoded = try JSONDecoder().decode(PhoneCalendarState.self, from: encoded)
        precondition(decoded.calendarID == journal.calendarID && decoded.dates == journal.dates)

        let today = Day(.now)
        let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: today.start)!
        let fixture = Block(title: "First task", start: morning.addingTimeInterval(5 * 60), minutes: 25)
        let morningPlan = Schedule(preview: [fixture])
        let result = morningPlan.suggestedStart(for: today, now: morning, minutes: 30)
        precondition(result == fixture.end)
        let schedule = Schedule(preview: recovered)
        do {
            try schedule.save(Block(title: "Clash", start: evening.addingTimeInterval(60), minutes: 5))
            preconditionFailure("Overlaps must be rejected")
        } catch Schedule.EditError.overlap {}
        var edit = next
        edit.title = "Updated title"
        try schedule.save(edit)
        precondition(schedule.blocks == [overnight, edit])
        try schedule.delete(overnight.id)
        precondition(schedule.blocks == [edit])
        try Data("invalid".utf8).write(to: file.url)
        let damaged = Schedule(file: file)
        precondition(damaged.loadError)
        do {
            try damaged.save(next)
            preconditionFailure("An unreadable schedule must not be overwritten")
        } catch Schedule.EditError.unreadable {}
        let original = try Data(contentsOf: file.url)
        precondition(original == Data("invalid".utf8))
        print("Daymark checks passed")
    }
}
