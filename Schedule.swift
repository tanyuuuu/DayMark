import Foundation
import SwiftUI
import UserNotifications

struct Block: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var start: Date
    var minutes: Int
    var reminder = true

    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    func overlaps(_ other: Block) -> Bool {
        start < other.end && other.start < end
    }
}

struct Day {
    let start: Date
    let end: Date

    init(_ date: Date, calendar: Calendar = .current) {
        start = calendar.startOfDay(for: date)
        end = calendar.date(byAdding: .day, value: 1, to: start)!
    }

    func time(from input: String, calendar: Calendar = .current) -> Date? {
        guard let parts = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().wholeMatch(of: #/([0-9]{1,2})(?::([0-9]{2}))?\s*(am|pm)?/#),
              var hour = Int(parts.1) else { return nil }
        let minute = parts.2.flatMap { Int($0) } ?? 0
        guard minute < 60 else { return nil }
        if let period = parts.3 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (period == "pm" ? 12 : 0)
        }
        guard hour < 24,
              let date = calendar.nextDate(after: start.addingTimeInterval(-1),
                  matching: DateComponents(hour: hour, minute: minute, second: 0),
                  matchingPolicy: .strict),
              date < end else { return nil }
        return date
    }

    func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }

    func blocks(in schedule: [Block]) -> [Block] {
        schedule.filter { $0.start < end && $0.end > start }
    }

    func scheduledMinutes(_ blocks: [Block]) -> Int {
        blocks.reduce(0) { $0 + Int(min($1.end, end).timeIntervalSince(max($1.start, start)) / 60) }
    }
}

struct CurrentMoment {
    let block: Block?
    let next: Block?
    let now: Date

    init(_ blocks: [Block], now: Date) {
        self.now = now
        block = blocks.first { $0.start <= now && now < $0.end }
        next = blocks.first { now < $0.start }
    }

    var title: String { block?.title ?? next?.title ?? "Nothing scheduled" }
    var label: String { block != nil ? "In progress" : next != nil ? "Up next" : "Your day" }
    var target: Date? { block?.end ?? next?.start }

    var countdown: String? {
        guard let target else { return nil }
        let seconds = max(0, Int(ceil(target.timeIntervalSince(now))))
        if seconds >= 3600 {
            return "\(seconds / 3600)h \(String(format: "%02d", (seconds / 60) % 60))m"
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct ScheduleFile {
    let url: URL

    static var standard: ScheduleFile {
        let root = URL.applicationSupportDirectory.appending(path: "Daymark", directoryHint: .isDirectory)
        return ScheduleFile(url: root.appending(path: "Schedule.json"))
    }

    func load() throws -> [Block] {
        do {
            return try JSONDecoder().decode([Block].self, from: Data(contentsOf: url))
                .sorted { $0.start < $1.start }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    func write(_ blocks: [Block]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(blocks).write(to: url, options: .atomic)
    }
}

@MainActor
final class Schedule: ObservableObject {
    @Published private(set) var blocks: [Block] = []
    @Published private(set) var notice: Notice = .unknown
    @Published private(set) var loadError = false
    let phone: PhoneCalendar
    private let file: ScheduleFile?
    private let center: UNUserNotificationCenter?
    private var refreshNeeded = false
    private var refreshTask: Task<Void, Never>?

    enum Notice { case unknown, off, denied, ready, failed }

    init(file: ScheduleFile = .standard) {
        self.file = file
        phone = PhoneCalendar(file: file.url.deletingLastPathComponent().appending(path: "PhoneCalendar.json"))
        center = .current()
        do { blocks = try file.load() } catch { loadError = true }
    }

    init(preview: [Block]) {
        file = nil
        phone = PhoneCalendar(file: nil)
        center = nil
        blocks = preview
        notice = .ready
    }

    func suggestedStart(for day: Day, now: Date, minutes: Int) -> Date {
        let calendar = Calendar.current
        let start: Date
        if day.start <= now && now < day.end {
            let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
            let rounded = minute.addingTimeInterval(Double(5 - calendar.component(.minute, from: minute) % 5) * 60)
            start = rounded < day.end ? rounded : minute
        } else {
            start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day.start) ?? day.start
        }
        var available = start
        for block in blocks where block.end > start {
            if block.start.timeIntervalSince(available) >= Double(minutes) * 60 { break }
            available = max(available, block.end)
        }
        return available < day.end ? available : start
    }

    func save(_ block: Block) throws {
        guard !blocks.contains(where: { $0.id != block.id && $0.overlaps(block) }) else {
            throw EditError.overlap
        }
        try replace(blocks.filter { $0.id != block.id } + [block])
    }

    func delete(_ id: UUID) throws {
        try replace(blocks.filter { $0.id != id })
    }

    private func replace(_ items: [Block]) throws {
        guard !loadError else { throw EditError.unreadable }
        let sorted = items.sorted { $0.start < $1.start }
        try file?.write(sorted)
        blocks = sorted
        refreshReminders()
        refreshPhoneCalendar()
    }

    enum EditError: LocalizedError {
        case overlap, unreadable

        var errorDescription: String? {
            switch self {
            case .overlap: return "This time overlaps another block. Choose a different start time or duration."
            case .unreadable: return "The saved schedule couldn’t be read. Your original file is still in Application Support."
            }
        }
    }

    func enableReminders() async {
        guard let center else { return }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            refreshReminders()
        } catch {
            notice = .failed
        }
    }

    func refreshPhoneCalendar() {
        if !loadError { phone.sync(blocks) }
    }

    func refreshReminders() {
        guard let center, !loadError else { return }
        refreshNeeded = true
        guard refreshTask == nil else { return }
        refreshTask = Task {
            while refreshNeeded {
                refreshNeeded = false
                await reconcileReminders(center)
            }
            refreshTask = nil
        }
    }

    private func reconcileReminders(_ center: UNUserNotificationCenter) async {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            notice = .denied
            return
        default:
            notice = .off
            return
        }

        let pending = await center.pendingNotificationRequests()
        let upcoming = blocks.filter { $0.reminder && $0.start > .now }
        let desired = Set(upcoming.map { $0.id.uuidString })
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !desired.contains($0) })

        let existing = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })
        var succeeded = true
        for block in upcoming {
            let id = block.id.uuidString
            let interval = block.start.timeIntervalSinceNow
            guard interval > 0 else { continue }
            let timestamp = block.start.timeIntervalSince1970
            if let request = existing[id],
               request.content.userInfo["start"] as? Double == timestamp,
               request.content.title == block.title {
                continue
            }

            let content = UNMutableNotificationContent()
            content.title = block.title
            content.body = "Time to start your scheduled block."
            content.sound = .default
            content.userInfo = ["start": timestamp]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, interval), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            } catch {
                succeeded = false
            }
        }
        notice = succeeded ? .ready : .failed
    }
}

extension Date {
    var clockText: String {
        let time = Calendar.current.dateComponents([.hour, .minute], from: self)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }
}
