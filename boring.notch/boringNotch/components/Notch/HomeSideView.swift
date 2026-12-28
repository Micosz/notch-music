//
//  HomeSideView.swift
//  boringNotch
//
//  The left side of Home: how much of Claude and Codex is used, above the apps opened last.
//

import Defaults
import SwiftUI

/// Asks CodexBar, which needs to be installed but not running.
@MainActor
final class AIUsageReader: ObservableObject {
    static let shared = AIUsageReader()
    private static let interval: TimeInterval = 5 * 60

    enum Service: String, CaseIterable, Identifiable {
        case claude, codex

        var id: Self { self }
        var name: String { rawValue.capitalized }
        var icon: String { self == .claude ? "asterisk" : "chevron.left.forwardslash.chevron.right" }
        var color: Color { self == .claude ? Color(red: 0.91, green: 0.53, blue: 0.38) : Color(red: 0.5, green: 0.76, blue: 1) }
    }

    @Published private(set) var usage: [Service: AIUsage] = [:]
    private var lastRead = Date.distantPast

    /// Only when the notch opens, as each reading starts CodexBar's tool. The last numbers stay until the new ones are there.
    func refresh() {
        guard Date.now.timeIntervalSince(lastRead) > Self.interval else { return }
        lastRead = .now
        for service in Service.allCases {
            Task {
                guard let data = await XPCHelperClient.shared.usage(of: service.rawValue), let new = AIUsage.read(data) else { return }
                withAnimation(Motion.glide) { usage[service] = new }
            }
        }
    }
}

struct HomeSideView: View {
    @Default(.showRecentApps) private var showsApps
    @Default(.showAIUsage) private var showsUsage
    @ObservedObject private var recent = RecentApps.shared
    @ObservedObject private var reader = AIUsageReader.shared
    /// The service under the pointer, whose limits take the place of the apps.
    @State private var detailed: AIUsageReader.Service?

    var body: some View {
        let hasApps = showsApps && !recent.apps.isEmpty
        let services = showsUsage ? AIUsageReader.Service.allCases.filter { reader.usage[$0] != nil } : []
        Group {
            if hasApps || !services.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        if hasApps { ClearRecentAppsButton() }
                        Spacer(minLength: 0)
                        ForEach(services) { service in
                            if let usage = reader.usage[service] {
                                AIUsageRing(service: service, usage: usage)
                                    .onHover { hovering in
                                        withAnimation(Motion.glide) {
                                            if hovering { detailed = service } else if detailed == service { detailed = nil }
                                        }
                                    }
                                    .transition(.bloom())
                            }
                        }
                    }
                    .frame(height: 18)
                    ZStack(alignment: .topLeading) {
                        if let detailed, let usage = reader.usage[detailed], showsUsage {
                            AIUsageDetails(service: detailed, usage: usage).transition(.bloom(anchor: .top))
                        } else if hasApps {
                            RecentAppsGrid().transition(.bloom())
                        }
                    }
                    // As high in every case, so the row above stays where it is
                    .frame(width: RecentAppsGrid.size.width, height: RecentAppsGrid.size.height, alignment: .topLeading)
                }
                .frame(width: RecentAppsGrid.size.width)
                .frame(maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .background {
            // Outside the condition above, as nothing is shown until the first numbers are there
            Color.clear.onAppear { if showsUsage { reader.refresh() } }
        }
    }
}

private struct AIUsageRing: View {
    let service: AIUsageReader.Service
    let usage: AIUsage

    var body: some View {
        let used = usage.used(at: .now)
        let color = used >= 90 ? .red : service.color
        HStack(spacing: 3) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: Double(used) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: service.icon)
                    .font(.system(size: service == .claude ? 8 : 6, weight: .bold))
                    .foregroundStyle(service.color)
            }
            .frame(width: 16, height: 16)
            Text(verbatim: "\(used)%")
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(used)))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(service.name) ใช้ไป \(used)%"))
    }
}

private struct AIUsageDetails: View {
    let service: AIUsageReader.Service
    let usage: AIUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: service.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(service.color)
            ForEach(Array(usage.windows.enumerated()), id: \.offset) { _, window in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(verbatim: window.name)
                        Spacer(minLength: 0)
                        Text(verbatim: "\(window.used(at: .now))%").monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    if let resetsAt = window.resetsAt, resetsAt > .now {
                        Text(verbatim: "รีเซ็ต \(Self.text(for: resetsAt))")
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        }
        .lineLimit(1)
    }

    private static func text(for date: Date) -> String {
        let time = date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent))
        if Calendar.autoupdatingCurrent.isDateInToday(date) { return time }
        return "\(date.formatted(.dateTime.weekday(.abbreviated).day().locale(Locale(identifier: "th")))) \(time)"
    }
}
