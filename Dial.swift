import SwiftUI

enum Palette {
    static let paper = Color(red: 0.973, green: 0.968, blue: 0.951)
    static let surface = Color(red: 0.992, green: 0.988, blue: 0.975)
    static let ink = Color(red: 0.113, green: 0.132, blue: 0.125)
    static let muted = Color(red: 0.33, green: 0.36, blue: 0.33)
    static let line = Color(red: 0.87, green: 0.88, blue: 0.85)
    static let dial = Color(red: 0.09, green: 0.12, blue: 0.111)
    static let dialMuted = Color(red: 0.65, green: 0.70, blue: 0.66)
    static let mint = Color(red: 0.72, green: 0.93, blue: 0.76)
    static let softMint = Color(red: 0.87, green: 0.93, blue: 0.86)
    static let green = Color(red: 0.18, green: 0.36, blue: 0.26)
}

struct DayDial: View {
    let day: Day
    let blocks: [Block]
    let now: Date
    let live: Bool
    let highlightedBlock: UUID?
    let chosenStart: Date?
    let draftMinutes: Int
    var chooseStart: (Date) -> Void
    @State private var hoveredStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let draftStart = hoveredStart ?? chosenStart
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let unit = min(size.width, size.height) / 320
                func point(_ fraction: Double, _ radius: CGFloat) -> CGPoint {
                    let angle = 2 * Double.pi * fraction - Double.pi / 2
                    return CGPoint(x: center.x + cos(angle) * radius * unit, y: center.y + sin(angle) * radius * unit)
                }
                func ring(_ radius: CGFloat, color: Color) {
                    let scaled = radius * unit
                    let circle = CGRect(x: center.x - scaled, y: center.y - scaled, width: scaled * 2, height: scaled * 2)
                    context.stroke(Path(ellipseIn: circle), with: .color(color), lineWidth: 1)
                }

                ring(112, color: .white.opacity(0.11))
                ring(99, color: .white.opacity(0.09))
                for tick in 0..<96 {
                    let fraction = Double(tick) / 96
                    let major = tick.isMultiple(of: 4)
                    var mark = Path()
                    mark.move(to: point(fraction, major ? 121 : 125))
                    mark.addLine(to: point(fraction, 131))
                    context.stroke(mark, with: .color(.white.opacity(major ? 0.43 : 0.19)), lineWidth: 1)
                }
                for hour in [0, 3, 6, 9, 12, 15, 18, 21] {
                    let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day.start) ?? day.start
                    let emphasized = hour.isMultiple(of: 6)
                    let label = Text(String(format: "%02d", hour))
                        .font(.system(size: 11, weight: emphasized ? .semibold : .regular, design: .monospaced))
                        .foregroundStyle(emphasized ? Color.white.opacity(0.92) : Palette.dialMuted)
                    context.draw(label, at: point(day.fraction(date), 149))
                }
            }
            ZStack {
                ForEach(blocks) { block in
                    let active = live && block.start <= now && now < block.end
                    let highlighted = active || block.id == highlightedBlock
                    DialArc(start: day.fraction(block.start), end: day.fraction(block.end))
                        .stroke(Palette.mint.opacity(highlighted ? 1 : 0.50),
                                style: StrokeStyle(lineWidth: highlighted ? 9 : 5, lineCap: .round))
                        .transition(.opacity)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: highlighted)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: blocks)
            if live {
                DialHand(fraction: day.fraction(now))
                    .stroke(Palette.mint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: day.fraction(now))
            }
            if let draftStart {
                let end = draftStart.addingTimeInterval(Double(draftMinutes) * 60)
                DialArc(start: day.fraction(draftStart), end: day.fraction(end))
                    .stroke(Palette.mint.opacity(0.85), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 5]))
            }
            VStack(spacing: 6) {
                Text(draftStart != nil ? "Task starts" : live ? "Local time" : "Time planned")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.dialMuted)
                if let time = draftStart ?? (live ? now : nil) {
                    Text(time.clockText)
                        .font(.system(size: 45, weight: .light, design: .monospaced))
                        .foregroundStyle(draftStart == nil ? .white : Palette.mint)
                        .contentTransition(.numericText())
                } else {
                    Text(durationLabel(day.scheduledMinutes(blocks)))
                        .font(.system(size: 34, weight: .light, design: .monospaced))
                        .foregroundStyle(.white)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: (draftStart ?? now).clockText)
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            GeometryReader { geometry in
                Circle()
                    .fill(.clear)
                    .contentShape(Circle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            hoveredStart = DialSelection.time(at: point, size: geometry.size, day: day)
                        case .ended:
                            hoveredStart = nil
                        }
                    }
                    .onTapGesture { point in
                        if let date = DialSelection.time(at: point, size: geometry.size, day: day) {
                            chooseStart(date)
                        }
                    }
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: day.start) { hoveredStart = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? "24-hour dial, local time \(now.clockText)" : "24-hour dial, \(durationLabel(day.scheduledMinutes(blocks))) planned")
        .accessibilityHint("To choose a start time with the keyboard, use Start time and duration.")
    }
}

enum DialSelection {
    static func time(at point: CGPoint, size: CGSize, day: Day) -> Date? {
        let x = point.x - size.width / 2
        let y = point.y - size.height / 2
        let width = min(size.width, size.height)
        let distance = hypot(x, y)
        guard distance >= width * 0.25, distance <= width * 0.5, width > 0 else { return nil }
        let angle = atan2(x, -y)
        let rotation = (angle < 0 ? angle + 2 * .pi : angle) / (2 * .pi)
        let count = Int(ceil(day.end.timeIntervalSince(day.start) / 900))
        let slot = min(count - 1, Int((Double(count) * rotation).rounded()))
        return day.start.addingTimeInterval(Double(slot) * 900)
    }
}

private struct DialArc: Shape {
    var start: Double
    var end: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(start, end) }
        set { (start, end) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) * 112 / 320
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius,
                    startAngle: .degrees(start * 360 - 90), endAngle: .degrees(end * 360 - 90), clockwise: false)
        return path
    }
}

private struct DialHand: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 320
        let angle = 2 * Double.pi * fraction - Double.pi / 2
        func point(_ radius: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + cos(angle) * radius * unit, y: rect.midY + sin(angle) * radius * unit)
        }
        let dot = point(112)
        var path = Path()
        path.move(to: point(94))
        path.addLine(to: point(130))
        path.addEllipse(in: CGRect(x: dot.x - 4, y: dot.y - 4, width: 8, height: 8))
        return path
    }
}

struct DayStrip: View {
    let day: Day
    let blocks: [Block]
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.13)).frame(height: 3)
                ForEach(blocks) { block in
                    let start = day.fraction(block.start)
                    let end = day.fraction(block.end)
                    Capsule().fill(Palette.mint.opacity(block.start <= now && now < block.end ? 1 : 0.48))
                        .frame(width: max(2, width * (end - start)), height: 5)
                        .offset(x: min(width - 2, width * start))
                }
                Circle().fill(Palette.mint)
                    .frame(width: 9, height: 9)
                    .offset(x: (width - 9) * day.fraction(now))
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: day.fraction(now))
            }
            .frame(height: geometry.size.height)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

func durationLabel(_ minutes: Int) -> String {
    guard minutes >= 60 else { return "\(minutes)m" }
    return minutes.isMultiple(of: 60) ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
}
