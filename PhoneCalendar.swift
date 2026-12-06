import EventKit
import Foundation
import SwiftUI

struct PhoneCalendarState: Codable {
    var calendarID: String
    var dates: Set<Date> = []

    static func upcoming(_ blocks: [Block], now: Date) -> [Block] {
        blocks.filter { $0.reminder && $0.start > now }
    }
}

@MainActor
final class PhoneCalendar: ObservableObject {
    struct Choice: Identifiable {
        var id: String
        var label: String
    }

    @Published private(set) var connected = false
    @Published private(set) var authorized = false
    @Published private(set) var choices: [Choice] = []
    @Published private(set) var error: String?
    @Published private(set) var working = false

    private let file: URL?
    private lazy var store = EKEventStore()
    private var state: PhoneCalendarState?
    private var stateReadable = true
    private var syncTask: Task<Void, Never>?

    init(file: URL?) {
        self.file = file
        guard let file else { return }
        do {
            state = try JSONDecoder().decode(PhoneCalendarState.self, from: Data(contentsOf: file))
            connected = state != nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
        } catch {
            stateReadable = false
            self.error = "Daymark couldn’t read its saved calendar connection."
        }
    }

    func loadChoices() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else {
            choices = []
            return
        }
        choices = store.calendars(for: .event)
            .filter { $0.source.sourceType == .calDAV && $0.allowsContentModifications }
            .map { Choice(id: $0.calendarIdentifier, label: "\($0.title) · \($0.source.title)") }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    func requestAccess() async {
        guard !working, stateReadable, file != nil else { return }
        working = true
        defer { working = false }
        do {
            _ = try await store.requestFullAccessToEvents()
            loadChoices()
            error = authorized ? nil : "Allow Daymark in System Settings → Privacy & Security → Calendars."
        } catch {
            self.error = error.localizedDescription
        }
    }

    func connect(_ id: String, blocks: [Block]) {
        guard state == nil, authorized, choices.contains(where: { $0.id == id }) else { return }
        update {
            try persist(PhoneCalendarState(calendarID: id))
            try reconcile(blocks: blocks)
        }
    }

    func disconnect() {
        guard state != nil else { return }
        syncTask?.cancel()
        update {
            try reconcile(blocks: [])
            try persist(nil)
        }
    }

    func sync(_ blocks: [Block]) {
        guard state != nil else { return }
        syncTask?.cancel()
        syncTask = Task {
            guard !Task.isCancelled else { return }
            update { try reconcile(blocks: blocks) }
        }
    }

    private func update(_ operation: () throws -> Void) {
        guard stateReadable else { return }
        do {
            try operation()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func persist(_ value: PhoneCalendarState?) throws {
        guard let file else { return }
        if let value {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
        } else {
            try FileManager.default.removeItem(at: file)
        }
        state = value
        connected = value != nil
    }

    private func reconcile(blocks: [Block]) throws {
        guard var state else { return }
        loadChoices()
        guard authorized else { throw SyncError.access }
        guard let calendar = store.calendar(withIdentifier: state.calendarID), calendar.allowsContentModifications else {
            throw SyncError.calendar
        }

        let now = Date()
        let upcoming = PhoneCalendarState.upcoming(blocks, now: now)
        let wanted = Set(upcoming.map(\.start))
        // Keep both dates until Calendar commits so a retry can find a moved event.
        state.dates.formUnion(wanted)
        state.dates = Set(state.dates.filter { $0 > now })
        try persist(state)
        if state.dates.isEmpty { return }

        var byID: [UUID: [EKEvent]] = [:]
        let days = Set(state.dates.map { Calendar.current.startOfDay(for: $0) })
        var seen: Set<String> = []
        for date in days {
            let day = Day(date)
            let predicate = store.predicateForEvents(withStart: day.start, end: day.end, calendars: [calendar])
            for event in store.events(matching: predicate) where event.startDate > now {
                guard let notes = event.notes, notes.hasPrefix(Self.tag),
                      let id = UUID(uuidString: String(notes.dropFirst(Self.tag.count)).trimmingCharacters(in: .whitespacesAndNewlines)),
                      seen.insert(event.eventIdentifier).inserted else { continue }
                byID[id, default: []].append(event)
            }
        }

        var changed = false
        do {
            for block in upcoming {
                var matches = byID.removeValue(forKey: block.id) ?? []
                let preferred = matches.firstIndex { $0.startDate == block.start } ?? matches.indices.first
                let existing = preferred.map { matches.remove(at: $0) }
                let hasStartAlert = existing?.alarms?.contains { alarm in
                    alarm.type == .display
                        && (alarm.absoluteDate.map { $0 == block.start } ?? (alarm.relativeOffset == 0))
                } ?? false
                if existing?.title != block.title || existing?.startDate != block.start
                    || existing?.endDate != block.end || !hasStartAlert {
                    let event = existing ?? EKEvent(eventStore: store)
                    event.calendar = calendar
                    event.title = block.title
                    event.startDate = block.start
                    event.endDate = block.end
                    event.notes = Self.tag + block.id.uuidString
                    event.alarms = [Self.startAlarm()]
                    try store.save(event, span: .thisEvent, commit: false)
                    changed = true
                }
                if !matches.isEmpty { byID[block.id] = matches }
            }
            for event in byID.values.joined() {
                try store.remove(event, span: .thisEvent, commit: false)
                changed = true
            }
            if changed { try store.commit() }
        } catch {
            store.reset()
            throw error
        }
        if state.dates != wanted {
            state.dates = wanted
            try persist(state)
        }
    }

    static func startAlarm() -> EKAlarm {
        EKAlarm(relativeOffset: 0)
    }

    private static let tag = "Scheduled by Daymark\nDaymark ID: "

    enum SyncError: LocalizedError {
        case access, calendar
        var errorDescription: String? {
            switch self {
            case .access: return "Allow Daymark in System Settings → Privacy & Security → Calendars."
            case .calendar: return "Daymark can’t find your calendar. Re-enable the Google account in macOS Calendar."
            }
        }
    }
}
