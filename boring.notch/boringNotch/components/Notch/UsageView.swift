//
//  UsageView.swift
//  boringNotch
//
//  How much is left of each AI service, as a liquid inside its mark.
//

import SwiftUI

/// Asks CodexBar, which needs to be installed but not running.
@MainActor
final class AIUsageReader: ObservableObject {
    static let shared = AIUsageReader()
    private static let interval: TimeInterval = 5 * 60

    /// Empty for a service that could not be read, and missing until it was asked for.
    @Published private(set) var windows: [AIService: [AIUsageWindow]] = [:]
    private var lastRead: [String: Date] = [:]

    /// Each reading starts CodexBar's tool, so not more often than needed. The last numbers stay until the new ones are there.
    func refresh() {
        for (source, services) in Dictionary(grouping: AIService.allCases, by: \.source)
        where Date.now.timeIntervalSince(lastRead[source] ?? .distantPast) > Self.interval {
            lastRead[source] = .now
            Task {
                let data = await XPCHelperClient.shared.usage(of: source) ?? Data()
                for service in services {
                    let new = AIUsageWindow.read(data, for: service)
                    if !new.isEmpty || windows[service] == nil { windows[service] = new }
                    // Asked again the next time the page checks
                    if new.isEmpty { lastRead[source] = .now - Self.interval }
                }
            }
        }
    }
}

struct UsageView: View {
    @ObservedObject private var reader = AIUsageReader.shared

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(AIService.allCases.enumerated()), id: \.element) { index, service in
                UsageCard(service: service, windows: reader.windows[service], order: index).arrives(index * 2)
            }
        }
        .frame(height: UsageNotchSize.cardHeight)
        .padding(.top, UsageNotchSize.top)
        .task {
            while !Task.isCancelled {
                reader.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

struct UsageCard: View {
    let service: AIService
    /// Nil while it is being read.
    let windows: [AIUsageWindow]?
    let order: Int

    /// Starts empty, so the liquid is poured in as the page opens.
    @State private var level = 0.0
    @State private var stirred = Date.now
    @State private var isHovering = false

    var body: some View {
        // The numbers change by themselves when a window starts again
        TimelineView(.everyMinute) { context in
            let left = windows.flatMap { $0.isEmpty ? nil : $0.left(at: context.date) }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    UsageLiquid(service: service, level: level, isLow: left.map { $0 <= 10 } ?? false, stirred: stirred)
                        .frame(width: 64, height: 64)
                        .shadow(color: .black.opacity(0.5), radius: 5, y: 4)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: service.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(verbatim: left.map { "\($0)%" } ?? "–")
                            .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(left ?? 0)))
                            .animation(Motion.glide, value: left)
                        Text(verbatim: caption)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .minimumScaleFactor(0.7)
                }
                VStack(spacing: 5) {
                    ForEach(Array((windows ?? []).enumerated()), id: \.offset) { _, window in
                        UsageLimitRow(window: window, date: context.date, color: service.color, showsWait: isHovering)
                    }
                }
            }
            .lineLimit(1)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(isHovering ? 0.1 : 0.06)))
            .onChange(of: left, initial: true) { _, left in
                stirred = .now
                withAnimation(.spring(response: 1.1, dampingFraction: 0.72).delay(Double(order) * 0.1)) {
                    level = Double(left ?? 0) / 100
                }
            }
        }
        .tilts(cornerRadius: 18)
        .onHover { hovering in
            if hovering { stirred = .now }
            withAnimation(Motion.glide) { isHovering = hovering }
        }
        .help(hint)
        .accessibilityElement(children: .combine)
    }

    private var caption: String {
        guard let windows else { return "กำลังอ่าน" }
        if windows.isEmpty { return "อ่านไม่ได้" }
        return service == .antigravity ? "เหลือ (Claude)" : "เหลือ"
    }

    private var hint: String {
        if windows?.isEmpty == true { return "เปิด CodexBar แล้วดูว่า \(service == .gemini ? "Antigravity" : service.name) ล็อกอินอยู่ไหม" }
        switch service {
        case .gemini: return "โควตาโมเดล Gemini อ่านจาก Antigravity"
        case .antigravity: return "โควตาโมเดล Claude ใน Antigravity แยกจากโควตา Claude ของคุณ"
        case .claude, .codex: return ""
        }
    }
}

private struct UsageLimitRow: View {
    let window: AIUsageWindow
    let date: Date
    let color: Color
    /// How long it takes until it starts again, rather than when.
    let showsWait: Bool

    var body: some View {
        let left = window.left(at: date)
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(verbatim: window.name).foregroundStyle(.white.opacity(0.65))
                Text(verbatim: "\(left)%").monospacedDigit().foregroundStyle(.white)
                Spacer(minLength: 0)
                if let resetsAt = window.resetsAt, resetsAt > date {
                    Text(verbatim: showsWait ? wait(until: resetsAt) : time(of: resetsAt))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.65))
                        .contentTransition(.numericText())
                        .accessibilityLabel(Text(verbatim: "รีเซ็ต \(time(of: resetsAt))"))
                }
            }
            .font(.system(size: 10, weight: .medium))
            .minimumScaleFactor(0.8)
            Capsule().fill(.white.opacity(0.14))
                .overlay {
                    GeometryReader { geometry in
                        Capsule().fill(left <= 10 ? .red : color).frame(width: geometry.size.width * Double(left) / 100)
                    }
                }
                .frame(height: 3)
        }
    }

    private func time(of reset: Date) -> String {
        let time = reset.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent))
        if Calendar.autoupdatingCurrent.isDate(reset, inSameDayAs: date) { return time }
        return "\(reset.formatted(.dateTime.weekday(.abbreviated).day().locale(Locale(identifier: "th")))) \(time)"
    }

    private func wait(until reset: Date) -> String {
        let minutes = Int((reset.timeIntervalSince(date) / 60).rounded(.up))
        let (days, hours) = (minutes / (24 * 60), minutes / 60 % 24)
        if days > 0 { return "อีก \(days) วัน \(hours) ชม." }
        return hours > 0 ? "อีก \(hours) ชม. \(minutes % 60) น." : "อีก \(minutes) นาที"
    }
}

// MARK: - The liquid

/// The mark of a service, filled as high as what is left. Antigravity's hangs from the top.
struct UsageLiquid: View, Animatable {
    let service: AIService
    /// From 0 to 1.
    var level: Double
    let isLow: Bool
    /// When it was last moved. It swings, and calms down after a few seconds.
    let stirred: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, size in draw(in: context, size: size, at: timeline.date) }
        }
        .accessibilityHidden(true)
    }

    private func draw(in context: GraphicsContext, size: CGSize, at date: Date) {
        let bounds = CGRect(origin: .zero, size: size)
        let mark = service.mark(in: bounds)
        let color = isLow ? Color.red : service.color
        let hangs = service == .antigravity
        let level = min(max(level, 0), 1)
        let time = date.timeIntervalSinceReferenceDate
        let age = max(0, date.timeIntervalSince(stirred))
        // Nearly still at the very top and bottom, or it would look less than full or not quite empty
        let room = min(1, level * 8, (1 - level) * 8)
        let swing = reduceMotion ? 0 : 7 * exp(-1.4 * age) * room
        let ripple = reduceMotion ? 0 : (1.2 + 2 * exp(-age)) * room
        // The marks are narrow at their ends, so the last drops stand a little higher than they are
        let height = level > 0 ? 0.1 + 0.9 * level : 0
        let rest = bounds.height * (hangs ? height : 1 - height)

        func surface(_ x: Double, _ phase: Double) -> Double {
            let across = x / bounds.width
            return rest + swing * sin(age * 6) * (across - 0.5) * 2 + ripple * sin(across * 7 + time * 2.4 + phase)
        }
        func liquid(_ phase: Double) -> Path {
            Path { path in
                let edge = hangs ? 0 : bounds.height
                path.move(to: CGPoint(x: 0, y: edge))
                for x in stride(from: 0, through: bounds.width, by: 2) { path.addLine(to: CGPoint(x: x, y: surface(x, phase))) }
                path.addLine(to: CGPoint(x: bounds.width, y: edge))
                path.closeSubpath()
            }
        }

        context.fill(mark, with: .color(.white.opacity(0.13)))
        var inside = context
        inside.clip(to: mark)
        if level > 0 {
            inside.fill(liquid(2.4), with: .color(color.opacity(0.45)))
            inside.fill(liquid(0), with: .linearGradient(
                Gradient(colors: [color, color.darkened(by: 0.35)]),
                startPoint: CGPoint(x: 0, y: rest), endPoint: CGPoint(x: 0, y: hangs ? 0 : bounds.height)))
            if !reduceMotion {
                for bubble in 0..<6 {
                    let seed = Double(bubble)
                    let x = bounds.width * (0.18 + (seed * 0.37).truncatingRemainder(dividingBy: 0.68))
                    let way = (time * (0.16 + seed * 0.03) + seed * 0.31).truncatingRemainder(dividingBy: 1)
                    let start = hangs ? 0 : bounds.height
                    let y = start + (surface(x, 0) - start) * way
                    let radius = 1 + seed.truncatingRemainder(dividingBy: 3) * 0.6
                    inside.fill(
                        Path(ellipseIn: CGRect(x: x + 2 * sin(time * 2 + seed) - radius, y: y - radius, width: 2 * radius, height: 2 * radius)),
                        with: .color(.white.opacity(0.45 * (1 - way * way))))
                }
            }
        }
        // Light from the top left, so it looks like glass
        inside.fill(Path(bounds), with: .radialGradient(
            Gradient(colors: [.white.opacity(0.3), .clear]),
            center: CGPoint(x: bounds.width * 0.3, y: bounds.height * 0.2), startRadius: 0, endRadius: bounds.width * 0.55))
        if service == .codex {
            context.stroke(
                AIService.prompt(in: bounds), with: .color(.black.opacity(0.75)),
                style: StrokeStyle(lineWidth: bounds.width * 0.075, lineCap: .round, lineJoin: .round))
        }
    }
}

extension Color {
    fileprivate func darkened(by amount: Double) -> Color {
        Color(nsColor: NSColor(self).blended(withFraction: amount, of: .black) ?? NSColor(self))
    }
}

extension AIService {
    var color: Color {
        switch self {
        case .claude: Color(red: 0.91, green: 0.51, blue: 0.36)
        case .codex: Color(red: 0.93, green: 0.93, blue: 0.9)
        case .gemini: Color(red: 0.36, green: 0.62, blue: 1)
        case .antigravity: Color(red: 0.36, green: 0.82, blue: 0.56)
        }
    }

    /// Drawn after what each is known by: a burst, a flower with a prompt, a star with four points, an arch.
    fileprivate func mark(in rect: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        func circle(_ x: Double, _ y: Double, _ radius: Double) -> CGRect {
            let size = CGSize(width: 2 * radius * rect.width, height: 2 * radius * rect.height)
            return CGRect(origin: at(x - radius, y - radius), size: size)
        }
        return Path { path in
            switch self {
            case .claude:
                path.addEllipse(in: circle(0.5, 0.5, 0.2))
                for ray in 0..<10 {
                    let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: Double(ray) * .pi / 5)
                    let width = rect.width * 0.14
                    path.addRoundedRect(
                        in: CGRect(x: -width / 2, y: -rect.height / 2, width: width, height: rect.height / 2),
                        cornerSize: CGSize(width: width / 2, height: width / 2), transform: turn)
                }
            case .codex:
                path.addEllipse(in: circle(0.5, 0.5, 0.28))
                for petal in 0..<6 {
                    let angle = Double(petal) * .pi / 3
                    path.addEllipse(in: circle(0.5 + 0.24 * cos(angle), 0.5 + 0.24 * sin(angle), 0.25))
                }
            case .gemini:
                path.move(to: at(0.5, 0))
                path.addQuadCurve(to: at(1, 0.5), control: at(0.6, 0.4))
                path.addQuadCurve(to: at(0.5, 1), control: at(0.6, 0.6))
                path.addQuadCurve(to: at(0, 0.5), control: at(0.4, 0.6))
                path.addQuadCurve(to: at(0.5, 0), control: at(0.4, 0.4))
                path.closeSubpath()
            case .antigravity:
                path.move(to: at(0.02, 0.93))
                path.addCurve(to: at(0.5, 0.04), control1: at(0.2, 0.8), control2: at(0.26, 0.04))
                path.addCurve(to: at(0.98, 0.93), control1: at(0.74, 0.04), control2: at(0.8, 0.8))
                path.addCurve(to: at(0.5, 0.58), control1: at(0.86, 1), control2: at(0.72, 0.58))
                path.addCurve(to: at(0.02, 0.93), control1: at(0.28, 0.58), control2: at(0.14, 1))
                path.closeSubpath()
            }
        }
    }

    fileprivate static func prompt(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.32, y: rect.height * 0.37))
            path.addLine(to: CGPoint(x: rect.width * 0.45, y: rect.height * 0.5))
            path.addLine(to: CGPoint(x: rect.width * 0.32, y: rect.height * 0.63))
            path.move(to: CGPoint(x: rect.width * 0.53, y: rect.height * 0.63))
            path.addLine(to: CGPoint(x: rect.width * 0.69, y: rect.height * 0.63))
        }
    }
}
