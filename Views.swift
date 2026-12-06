import SwiftUI

struct Planner: View {
    @ObservedObject var schedule: Schedule
    @ObservedObject var window: DaymarkWindow
    let previewTime: Date?
    @State private var chosenDay: Date?
    @State private var hoveredBlock: UUID?
    @State private var editing: Block?
    @State private var showPhoneSetup = false
    @State private var showMacHelp = false
    @State private var showDatePicker = false
    @State private var showTiming = false
    @State private var taskName = ""
    @State private var manualStart: Date?
    @State private var taskMinutes = 30
    @State private var quickError: String?
    @FocusState private var taskFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = previewTime ?? context.date
            let day = Day(chosenDay ?? now)
            let items = day.blocks(in: schedule.blocks)
            let live = day.start <= now && now < day.end
            VStack(spacing: 0) {
                header
                Rectangle().fill(Palette.line).frame(height: 1)
                HStack(alignment: .top, spacing: 28) {
                    dialPanel(day: day, items: items, now: now, live: live)
                        .frame(minWidth: 306, idealWidth: 368, maxWidth: 420)
                    agenda(day: day, items: items, now: now, live: live)
                        .frame(minWidth: 352, maxWidth: .infinity)
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper)
            .sheet(item: $editing) { block in
                BlockEditor(block: block, schedule: schedule)
            }
            .sheet(isPresented: $showPhoneSetup) {
                PhoneSetup(phone: schedule.phone, schedule: schedule)
            }
            .alert("Mac reminders are off", isPresented: $showMacHelp) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Open System Settings → Notifications → Daymark and turn on Allow notifications.")
            }
            .onChange(of: window.newBlockRequest) {
                if window.takeNewBlockRequest() { taskFocused = true }
            }
            .onAppear {
                if window.takeNewBlockRequest() { taskFocused = true }
            }
            .onChange(of: day.start) {
                manualStart = nil
                quickError = nil
            }
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.green)
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Palette.green)
                .accessibilityHidden(true)
            Text("Daymark").font(.system(size: 18, weight: .semibold))
            Spacer()
            Button {
                window.setCompact(true)
            } label: {
                Label("Mini window", systemImage: "rectangle.inset.filled")
            }
            .buttonStyle(DaymarkButton())
            .help("Keep the countdown above other windows")
            PlannerOptions(phone: schedule.phone, notice: schedule.notice, pinned: window.pinned,
                           togglePin: { window.setPinned(!window.pinned) },
                           macReminders: {
                               if schedule.notice == .denied {
                                   showMacHelp = true
                               } else {
                                   Task { await schedule.enableReminders() }
                               }
                           }, phoneReminders: { showPhoneSetup = true })
        }
        .padding(.horizontal, 24)
        .frame(height: 56)
    }

    private func dialPanel(day: Day, items: [Block], now: Date, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Tap the dial to set a start time", systemImage: "cursorarrow")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.dialMuted)

            Spacer(minLength: 0)

            DayDial(day: day, blocks: items, now: now, live: live, highlightedBlock: hoveredBlock,
                    chosenStart: manualStart, draftMinutes: taskMinutes) { date in
                guard !schedule.loadError else { return }
                manualStart = date
                quickError = nil
                taskFocused = true
            }
                .frame(maxWidth: 328)
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            Spacer(minLength: 0)

            Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
            if live {
                let moment = CurrentMoment(items, now: now)
                MomentLine(moment: moment)
            } else {
                HStack {
                    Text("Scheduled time").foregroundStyle(Palette.dialMuted)
                    Spacer()
                    Text(durationLabel(day.scheduledMinutes(items))).monospacedDigit()
                }
                .font(.system(size: 13, weight: .medium))
                .frame(height: 40)
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity)
        .background(Palette.dial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func agenda(day: Day, items: [Block], now: Date, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            dateHeading(day: day, now: now, live: live)

            quickAdd(day: day, now: now)

            if schedule.loadError {
                Label("Couldn’t read your saved schedule", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }

            Text("Tasks")
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 23, weight: .light))
                        .foregroundStyle(Palette.green)
                    Text("No tasks yet")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Use the task field above to plan your day.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.line))
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(items) { block in
                            blockRow(block, now: now, live: live)
                                .transition(.opacity.combined(with: .offset(y: 5)))
                        }
                    }
                    .padding(2)
                }
                .defaultScrollAnchor(.top)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: items)
            }
        }
        .padding(.top, 4)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func blockRow(_ block: Block, now: Date, live: Bool) -> some View {
        let active = live && block.start <= now && now < block.end
        let timing = "\(block.start.clockText)–\(block.end.clockText)"
        return Button {
            editing = block
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.start.clockText)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                    Text(block.end.clockText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }
                .frame(width: 54, alignment: .leading)
                RoundedRectangle(cornerRadius: 1)
                    .fill(active ? Palette.green : Palette.line)
                    .frame(width: 2, height: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(active ? "In progress" : durationLabel(block.minutes))
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
            .contentShape(Rectangle())
            .background(active || hoveredBlock == block.id ? Palette.softMint : Palette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.line))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled(false)
        .onHover { over in animate { hoveredBlock = over ? block.id : nil } }
        .accessibilityLabel("\(block.title), \(timing), \(durationLabel(block.minutes))")
        .accessibilityHint("Edit task")
        .help("Edit \(block.title)")
        .disabled(schedule.loadError)
    }

    private func dateHeading(day: Day, now: Date, live: Bool) -> some View {
        let selection = Binding(
            get: { chosenDay ?? now },
            set: { date in
                animate { chosenDay = Calendar.current.isDate(date, inSameDayAs: now) ? nil : date }
                showDatePicker = false
            }
        )
        return VStack(alignment: .leading, spacing: 4) {
            Button { showDatePicker.toggle() } label: {
                HStack(spacing: 10) {
                    Text(live ? "Today" : day.start.formatted(.dateTime.weekday(.wide)))
                        .font(.system(size: 38, weight: .regular))
                        .tracking(-1.5)
                        .contentTransition(.opacity)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose a day")
            .accessibilityValue(day.start.formatted(date: .complete, time: .omitted))
            .help("Choose a day")
            .popover(isPresented: $showDatePicker, arrowEdge: .bottom) {
                VStack(alignment: .trailing, spacing: 12) {
                    DatePicker("Plan a day", selection: selection, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .frame(width: 240)
                    Button("Back to today") { selection.wrappedValue = now }
                        .disabled(live)
                }
                .padding(12)
            }
            Text(day.start.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func quickAdd(day: Day, now: Date) -> some View {
        let suggested = schedule.suggestedStart(for: day, now: now, minutes: taskMinutes)
        let start = Binding(
            get: { manualStart ?? suggested },
            set: { manualStart = Calendar.current.dateInterval(of: .minute, for: $0)?.start ?? $0 }
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("What do you need to do?", text: $taskName)
                    .font(.system(size: 14))
                    .textFieldStyle(.plain)
                    .focused($taskFocused)
                    .accessibilityLabel("Task name")
                    .onSubmit { addTask(day: day) }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(taskFocused ? Palette.green : Palette.line))
                Button { addTask(day: day) } label: {
                    Label("Add task", systemImage: "plus")
                }
                .buttonStyle(DaymarkButton(primary: true))
                .disabled(taskName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Button { showTiming.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text("\(start.wrappedValue.clockText)  ·  \(durationLabel(taskMinutes))")
                        .monospacedDigit()
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(manualStart == nil ? Palette.muted : Palette.green)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start time and duration")
            .accessibilityValue("\(start.wrappedValue.clockText), \(durationLabel(taskMinutes))")
            .help("Change the start time or duration")
            .popover(isPresented: $showTiming, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    DatePicker("Starts", selection: start, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.stepperField)
                    Picker("Duration", selection: $taskMinutes) {
                        ForEach([5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 180], id: \.self) { minutes in
                            Text(durationLabel(minutes)).tag(minutes)
                        }
                    }
                    HStack {
                        Button("Use next free time") { manualStart = nil }
                            .disabled(manualStart == nil)
                        Spacer()
                        Button("Done") { showTiming = false }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .frame(width: 244)
                .padding(16)
            }
            if let quickError {
                Text(quickError).font(.system(size: 12)).foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line))
        .disabled(schedule.loadError)
    }

    private func addTask(day: Day) {
        let title = taskName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let now = previewTime ?? .now
        let start = manualStart ?? schedule.suggestedStart(for: day, now: now, minutes: taskMinutes)
        do {
            try schedule.save(Block(title: title, start: start, minutes: taskMinutes))
            taskName = ""
            manualStart = nil
            quickError = nil
            taskFocused = true
        } catch {
            quickError = error.localizedDescription
        }
    }

    private func animate(_ changes: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2), changes)
    }
}

struct CompactPlanner: View {
    @ObservedObject var schedule: Schedule
    @ObservedObject var window: DaymarkWindow
    let previewTime: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = previewTime ?? context.date
            let day = Day(now)
            let items = day.blocks(in: schedule.blocks)
            let moment = CurrentMoment(items, now: now)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Daymark", systemImage: "clock")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(now.clockText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Palette.dialMuted)
                    Button {
                        window.setCompact(false)
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 30, height: 26)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("Open the full timetable")
                    .accessibilityLabel("Open the full timetable")
                }
                Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
                MomentLine(moment: moment)
                DayStrip(day: day, blocks: items, now: now)
                HStack {
                    Text("00")
                    Spacer()
                    Text("06")
                    Spacer()
                    Text("12")
                    Spacer()
                    Text("18")
                    Spacer()
                    Text("24")
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Palette.dialMuted)
                .padding(.top, -8)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
            .background(Palette.dial)
        }
        .preferredColorScheme(.dark)
    }
}

private struct MomentLine: View {
    let moment: CurrentMoment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(moment.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.dialMuted)
                Text(moment.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
            if let countdown = moment.countdown {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(moment.block == nil ? "Starts in" : "Time left")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.dialMuted)
                    Text(countdown)
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .foregroundStyle(Palette.mint)
                        .contentTransition(.numericText(countsDown: true))
                }
            }
        }
        .frame(height: 40)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.19), value: moment.countdown)
    }
}

struct DaymarkButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var primary = false
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? .white : Palette.ink)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(primary ? Palette.green : selected ? Palette.softMint : Palette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(primary ? .clear : Palette.line))
            .opacity(isEnabled ? 1 : 0.52)
            .overlay {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.09))
                }
            }
    }
}

struct BlockEditor: View {
    let schedule: Schedule
    @State private var block: Block
    @State private var minutes: String
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(block: Block, schedule: Schedule) {
        self.schedule = schedule
        _block = State(initialValue: block)
        _minutes = State(initialValue: String(block.minutes))
    }

    private var editing: Bool { schedule.blocks.contains { $0.id == block.id } }
    private var valid: Bool {
        !block.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (Int(minutes).map { (1...1440).contains($0) } ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(editing ? "Edit task" : "New task")
                .font(.system(size: 27, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 6) {
                Text("Task").font(.system(size: 12, weight: .medium))
                TextField("What are you making time for?", text: $block.title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))
                    .focused($nameFocused)
                    .accessibilityLabel("Task")
            }

            HStack(spacing: 10) {
                DatePicker("Starts", selection: $block.start, displayedComponents: [.date, .hourAndMinute])
                    .accessibilityLabel("Start date and time")
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Text("Duration").font(.system(size: 12, weight: .medium))
                TextField("Minutes", text: $minutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 50)
                    .monospacedDigit()
                    .accessibilityLabel("Duration in minutes")
                Text("min")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .padding(.trailing, 4)
                ForEach([15, 30, 60, 90], id: \.self) { value in
                    Button(durationLabel(value)) { minutes = String(value) }
                        .buttonStyle(DaymarkButton(selected: minutes == String(value)))
                }
            }
            Toggle("Remind me at the start", isOn: $block.reminder)
            if block.reminder && block.start <= .now {
                Text("Reminders are sent for future start times.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            } else if block.reminder && schedule.notice != .ready {
                Text("Enable macOS reminders in the planner to receive alerts.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(.red)
            }

            HStack(spacing: 8) {
                if editing {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(editing ? "Save changes" : "Add task") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
        }
        .padding(24)
        .frame(width: 458)
        .background(Palette.paper)
        .tint(Palette.green)
        .onAppear { nameFocused = true }
        .alert("Delete this task?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                do {
                    try schedule.delete(block.id)
                    dismiss()
                } catch {
                    self.error = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func save() {
        guard valid, let duration = Int(minutes) else { return }
        block.title = block.title.trimmingCharacters(in: .whitespacesAndNewlines)
        block.start = Calendar.current.dateInterval(of: .minute, for: block.start)?.start ?? block.start
        block.minutes = duration
        do {
            try schedule.save(block)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}


private struct PlannerOptions: View {
    @ObservedObject var phone: PhoneCalendar
    let notice: Schedule.Notice
    let pinned: Bool
    let togglePin: () -> Void
    let macReminders: () -> Void
    let phoneReminders: () -> Void

    var body: some View {
        Menu {
            Button(action: togglePin) {
                Label(pinned ? "Unpin planner window" : "Keep planner on top", systemImage: "pin")
            }
            Divider()
            switch notice {
            case .ready:
                Label("Mac reminders on", systemImage: "bell")
            case .unknown:
                Text("Checking Mac reminders")
            case .off, .denied, .failed:
                Button(action: macReminders) {
                    Label(notice == .denied ? "Mac reminder settings" : "Enable Mac reminders", systemImage: "bell")
                }
            }
            Button(action: phoneReminders) {
                Label(phone.connected && phone.error != nil ? "Check phone reminders" : "Phone reminders", systemImage: "iphone")
            }
        } label: {
            Image(systemName: phone.error == nil ? "ellipsis.circle" : "exclamationmark.circle")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 30, height: 32)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Planner options")
        .help("Window and reminder settings")
    }
}

private struct PhoneSetup: View {
    @ObservedObject var phone: PhoneCalendar
    @ObservedObject var schedule: Schedule
    @State private var chosen = ""
    @State private var confirmDisconnect = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Android reminders")
                .font(.system(size: 26, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Daymark adds tasks with reminders to a Google calendar you choose. Google Calendar sends the alert on your Android phone.")
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Palette.muted)
            if phone.connected {
                Label("Calendar connected", systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.green)
                Text("Open Google Calendar on your phone with the same account and allow notifications.")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Add your Google account to macOS Calendar first. Use the same account on Android and allow Google Calendar notifications.")
                    .fixedSize(horizontal: false, vertical: true)
                if phone.authorized {
                    if phone.choices.isEmpty {
                        Text("No writable online calendars found. Enable Calendars for your Google account, then refresh.")
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Picker("Google calendar", selection: $chosen) {
                            Text("Choose your Google calendar").tag("")
                            ForEach(phone.choices) { Text($0.label).tag($0.id) }
                        }
                    }
                }
            }
            if let error = phone.error {
                Text(error).font(.system(size: 12)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if phone.connected {
                    Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                } else {
                    Button("Setup guide") {
                        openURL(URL(string: "https://support.google.com/calendar/answer/99358")!)
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                if phone.connected && phone.error != nil {
                    Button("Retry") { schedule.refreshPhoneCalendar() }
                        .buttonStyle(.borderedProminent)
                } else if !phone.connected && !phone.authorized {
                    Button("Allow calendar access") { Task { await phone.requestAccess() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(phone.working)
                } else if !phone.connected && phone.choices.isEmpty {
                    Button("Refresh") { phone.loadChoices() }
                        .buttonStyle(.borderedProminent)
                } else if !phone.connected {
                    Button("Connect") { phone.connect(chosen, blocks: schedule.loadError ? [] : schedule.blocks) }
                        .buttonStyle(.borderedProminent)
                        .disabled(chosen.isEmpty || schedule.loadError)
                }
            }
        }
        .padding(24)
        .frame(width: 475)
        .background(Palette.paper)
        .tint(Palette.green)
        .onAppear { phone.loadChoices() }
        .alert("Disconnect phone reminders?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) { phone.disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Daymark will remove the upcoming events it added to this calendar.")
        }
    }
}
