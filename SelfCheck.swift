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
