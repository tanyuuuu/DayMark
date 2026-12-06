import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class DaymarkWindow: ObservableObject {
    @Published private(set) var pinned: Bool
    @Published private(set) var newBlockRequest = 0
    private var pendingNewBlock = false

    private let schedule: Schedule
    private let previewTime: Date?
    private let defaults: UserDefaults?
    private var compact = false
    private var plannerFrame: NSRect?
    private var compactFrame: NSRect?
    private let window: NSWindow

    init(schedule: Schedule, previewTime: Date? = nil) {
        self.schedule = schedule
        self.previewTime = previewTime
        defaults = previewTime == nil ? .standard : nil
        pinned = defaults?.bool(forKey: "plannerPinned") ?? false
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 916, height: 644),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Daymark"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.tabbingMode = .disallowed
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()
        configureWindow()
        if defaults?.bool(forKey: "compactMode") == true {
            setCompact(true, animate: false)
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func setPinned(_ value: Bool) {
        pinned = value
        defaults?.set(value, forKey: "plannerPinned")
        updateLevel()
    }

    func toggleCompact() {
        setCompact(!compact)
        show()
    }

    func newBlock() {
        setCompact(false, animate: false)
        show()
        guard !compact, window.attachedSheet == nil else { return }
        pendingNewBlock = true
        newBlockRequest += 1
    }

    func takeNewBlockRequest() -> Bool {
        defer { pendingNewBlock = false }
        return pendingNewBlock
    }

    func setCompact(_ value: Bool, animate: Bool = true) {
        guard compact != value, window.attachedSheet == nil else { return }
        let existing = window.frame
        if compact {
            compactFrame = existing
        } else {
            plannerFrame = existing
        }

        compact = value
        defaults?.set(value, forKey: "compactMode")
        configureWindow()

        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? existing
        let candidate: NSRect
        if compact {
            let size = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 348, height: 150)).size
            candidate = compactFrame ?? NSRect(x: screen.maxX - size.width - 20, y: screen.maxY - size.height - 20,
                                                width: size.width, height: size.height)
        } else {
            candidate = plannerFrame ?? existing
        }
        let target = NSRect(
            x: max(screen.minX, min(candidate.minX, screen.maxX - candidate.width)),
            y: max(screen.minY, min(candidate.minY, screen.maxY - candidate.height)),
            width: candidate.width, height: candidate.height
        )
        window.setFrame(target, display: true,
                        animate: animate && window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func configureWindow() {
        if compact {
            window.contentMinSize = NSSize(width: 348, height: 150)
            window.contentMaxSize = window.contentMinSize
            window.appearance = NSAppearance(named: .darkAqua)
            installGlass(CompactPlanner(schedule: schedule, window: self, previewTime: previewTime), material: .popover)
        } else {
            window.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            window.contentMinSize = NSSize(width: 790, height: 500)
            window.appearance = NSAppearance(named: .aqua)
            installGlass(Planner(schedule: schedule, window: self, previewTime: previewTime), material: .sidebar)
        }
        updateLevel()
    }

    private func installGlass<Content: View>(_ content: Content, material: NSVisualEffectView.Material) {
        let glass = NSVisualEffectView()
        glass.material = material
        glass.blendingMode = .behindWindow
        glass.state = .active
        let hosting = NSHostingView(rootView: content)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: glass.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: glass.bottomAnchor)
        ])
        window.contentView = glass
    }

    private func updateLevel() {
        window.level = compact || pinned ? .floating : .normal
        window.collectionBehavior = compact || pinned ? [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications] : []
    }

    func capture(to url: URL) throws {
        guard let view = (window.attachedSheet ?? window).contentView else { throw CocoaError(.fileWriteUnknown) }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var schedule: Schedule!
    private var daymark: DaymarkWindow!
    private var statusItem: NSStatusItem?
    private let captureDirectory: URL?
    private var captureFailed = false

    init(captureDirectory: URL?) {
        self.captureDirectory = captureDirectory
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let captureDirectory {
            let now = Calendar.current.date(bySettingHour: 10, minute: 23, second: 17, of: .now)!
            let day = Day(now)
            func sample(_ hour: Int, _ minute: Int, _ title: String, _ duration: Int) -> Block {
                Block(title: title,
                      start: Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day.start)!,
                      minutes: duration)
            }
            schedule = Schedule(preview: [
                sample(7, 15, "Morning walk", 30),
                sample(8, 30, "Plan the day", 25),
                sample(10, 0, "Study session", 45),
                sample(12, 0, "Lunch break", 40),
                sample(15, 0, "Project time", 90),
                sample(19, 0, "Evening reading", 45)
            ])
            daymark = DaymarkWindow(schedule: schedule, previewTime: now)
            daymark.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.capture("planner", in: captureDirectory)
                self.daymark.setCompact(true, animate: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    self.capture("compact", in: captureDirectory)
                    self.daymark.newBlock()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        self.capture("quick-add", in: captureDirectory)
                        exit(self.captureFailed ? 1 : 0)
                    }
                }
            }
            return
        }

        schedule = Schedule()
        daymark = DaymarkWindow(schedule: schedule)
        UNUserNotificationCenter.current().delegate = self
        schedule.refreshReminders()
        schedule.refreshPhoneCalendar()

        let menu = NSMenu()
        menu.addItem(withTitle: "Daymark", action: nil, keyEquivalent: "")
        menu.items[0].submenu = actions()
        let edit = menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        let editing = NSMenu(title: "Edit")
        for (title, selector, key) in [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a")
        ] {
            editing.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        edit.submenu = editing
        NSApp.mainMenu = menu

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "Daymark")
        item.button?.toolTip = "Daymark"
        item.button?.target = self
        item.button?.action = #selector(show)
        statusItem = item

        daymark.show()
    }

    private func capture(_ name: String, in directory: URL) {
        do {
            try daymark.capture(to: directory.appendingPathComponent(name + ".png"))
        } catch {
            fputs("Preview capture failed: \(error)\n", stderr)
            captureFailed = true
        }
    }

    private func actions() -> NSMenu {
        let menu = NSMenu()
        for (title, action, key) in [
            ("Show Daymark", #selector(show), "1"),
            ("Toggle compact mode", #selector(toggleCompact), "2"),
            ("New task", #selector(newBlock), "n")
        ] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
        }
        let close = menu.addItem(withTitle: "Close window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        close.target = nil
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Daymark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func show() { daymark.show() }
    @objc private func toggleCompact() { daymark.toggleCompact() }
    @objc private func newBlock() { daymark.newBlock() }

    func applicationDidBecomeActive(_ notification: Notification) {
        schedule?.refreshReminders()
        schedule?.refreshPhoneCalendar()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        daymark?.show()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { daymark?.show() }
    }
}

@main
struct DaymarkApp {
    @MainActor
    static func main() throws {
        let args = CommandLine.arguments
        if args.contains("--check") {
            try SelfCheck.run()
            return
        }
        let capture = args.count == 3 && args[1] == "--capture"
            ? URL(fileURLWithPath: args[2], isDirectory: true) : nil
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate(captureDirectory: capture)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
