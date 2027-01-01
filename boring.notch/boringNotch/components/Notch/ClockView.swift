//
//  ClockView.swift
//  boringNotch
//

import AppKit
import SwiftUI

/// The time or the weekday with its date, kept up to date every minute.
struct ClockText: View {
    enum Style { case time, day, fullDay }
    let style: Style

    var body: some View {
        TimelineView(.everyMinute) { context in
            let text = text(for: context.date)
            Text(text)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(Motion.glide, value: text)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func text(for date: Date) -> String {
        switch style {
        // shortcut: always 24-hour, "2:32 PM" does not fit beside the notch; add a setting if someone needs 12-hour
        case .time: date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .autoupdatingCurrent, calendar: .autoupdatingCurrent))
        case .day: date.formatted(.dateTime.weekday(.abbreviated).day())
        case .fullDay: date.formatted(.dateTime.weekday(.wide).day())
        }
    }
}

/// The day and the time, drawn once so the day glides from the left of the closed notch to above the time when it opens.
struct DayAndTime: View {
    let sideOffset: CGFloat
    let sideWidth: CGFloat
    let isStacked: Bool

    var body: some View {
        ZStack {
            ClockText(style: .day)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.gray)
                .scaleEffect(isStacked ? 9.0 / 13.0 : 1)
                .frame(width: sideWidth)
                .offset(x: isStacked ? sideOffset : -sideOffset, y: isStacked ? -6.5 : 0)
            ClockText(style: .time)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .scaleEffect(isStacked ? 12.0 / 13.0 : 1)
                .frame(width: sideWidth)
                .offset(x: sideOffset, y: isStacked ? 5 : 0)
        }
    }
}

/// Takes the player's place in Home while no music is playing.
struct ClockHomeView: View {
    @ObservedObject private var musicManager = MusicManager.shared
    @State private var isHoveringPlay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasPausedSong: Bool {
        !musicManager.songTitle.isEmpty && !(musicManager.bundleIdentifier ?? "").isEmpty
    }

    private var youTubeMusicURL: URL? {
        guard !YouTubeMusicDevice.configuration().isRemote else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: YouTubeMusicConfiguration.default.bundleIdentifier)
    }

    var body: some View {
        VStack(spacing: 2) {
            time
            ClockText(style: .fullDay)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.gray)
            if hasPausedSong {
                playPill(title: musicManager.songTitle, isLauncher: false) {
                    musicManager.togglePlay()
                }
            } else if let appURL = youTubeMusicURL {
                playPill(title: "YouTube Music", isLauncher: true) {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func playPill(title: String, isLauncher: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(isLauncher ? Color(red: 1, green: 0.12, blue: 0.22) : .white.opacity(0.18))
                        .frame(width: 18, height: 18)
                    Image(systemName: "play.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 0.7)
                }
                Text(title)
                    .lineLimit(1)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(isHoveringPlay ? 1 : 0.88))
            }
            .padding(.leading, 6)
            .padding(.trailing, 13)
            .padding(.vertical, 5)
            .background {
                Capsule()
                    .fill(.white.opacity(isHoveringPlay ? 0.16 : 0.08))
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(isHoveringPlay ? 0.34 : 0.2), .white.opacity(0.05)],
                                    startPoint: .top, endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    }
            }
            .shadow(color: .black.opacity(isHoveringPlay ? 0.35 : 0.15), radius: 6, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .scaleEffect(isHoveringPlay ? 1.04 : 1)
        .padding(.top, 6)
        .onHover { hovering in withAnimation(Motion.notchHover) { isHoveringPlay = hovering } }
    }

    private var time: some View {
        TimelineView(.everyMinute) { context in
            let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: context.date)
            HStack(spacing: 1) {
                digits(parts.hour ?? 0)
                Text(":")
                    .phaseAnimator(reduceMotion ? [1] : [1, 0.25]) { colon, opacity in
                        colon.opacity(opacity)
                    } animation: { _ in .easeInOut(duration: 1) }
                    .offset(y: -4)
                digits(parts.minute ?? 0)
            }
            .accessibilityElement()
            .accessibilityLabel(Text(context.date, style: .time))
        }
        .font(.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit())
        .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.62)], startPoint: .top, endPoint: .bottom))
    }

    private func digits(_ value: Int) -> some View {
        Text(String(format: "%02d", value))
            .contentTransition(.numericText(value: Double(value)))
            .animation(Motion.glide, value: value)
    }
}
