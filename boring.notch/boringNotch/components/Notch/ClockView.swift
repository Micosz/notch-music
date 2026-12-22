//
//  ClockView.swift
//  boringNotch
//

import SwiftUI

/// The time or the date, kept up to date every minute.
struct ClockText: View {
    enum Style { case time, day, fullDate }
    let style: Style

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(text(for: context.date))
                .monospacedDigit()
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
        case .day: date.formatted(.dateTime.day().month(.abbreviated))
        case .fullDate: date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }
}

/// Takes the player's place in Home while no music is playing.
struct ClockHomeView: View {
    @ObservedObject private var musicManager = MusicManager.shared

    var body: some View {
        VStack(spacing: 2) {
            ClockText(style: .time)
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            ClockText(style: .fullDate)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.gray)
            // A paused song can still be resumed from here
            if musicManager.bundleIdentifier != nil {
                Button { musicManager.togglePlay() } label: {
                    Label(musicManager.songTitle, systemImage: "play.fill")
                        .lineLimit(1)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
