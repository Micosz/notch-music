//
//  RecentAppsView.swift
//  boringNotch
//
//  The apps used last, as small icons beside the clock or the song.
//

import AppKit
import Combine
import SwiftUI

/// The apps the user went to last, newest first. Remembered when the notch starts again.
@MainActor
final class RecentApps: ObservableObject {
    static let shared = RecentApps()
    nonisolated static let most = 6
    private static let key = "recentApps"

    @Published private(set) var apps: [DockApp] = (UserDefaults.standard.stringArray(forKey: key) ?? [])
        .filter { FileManager.default.fileExists(atPath: $0) }
        .map { DockApp(url: URL(fileURLWithPath: $0), bundleID: nil) }
    private var changes: AnyCancellable?
    /// The app in front, and the processes of all that have been.
    private var front = NSWorkspace.shared.frontmostApplication
    private var fronts: Set<pid_t> = []

    private init() {
        if let front { fronts.insert(front.processIdentifier) }
        changes = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.cameToFront($0) }
    }

    /// macOS brings another app forward when one is quit or hidden. The user did not go to that one.
    private func cameToFront(_ app: NSRunningApplication) {
        let before = front
        // One that is new was opened, also when a launcher quits as soon as it has started it
        let isNew = fronts.insert(app.processIdentifier).inserted
        front = app
        // Only those that belong in the Dock, and not the notch's own settings
        guard app.activationPolicy == .regular, app != .current, let url = app.bundleURL else { return }
        Task {
            // It takes a moment until the one before counts as quit
            try? await Task.sleep(for: .milliseconds(400))
            if !isNew, let before, before.isTerminated || before.isHidden { return }
            add(url)
        }
    }

    /// Puts an app first. The others move back, and the last one makes room.
    nonisolated static func adding(_ path: String, to paths: [String]) -> [String] {
        Array(([path] + paths.filter { $0 != path }).prefix(most))
    }

    func clear() { save([]) }

    private func add(_ url: URL) {
        guard url.path != apps.first?.url.path else { return }
        let app = DockApp(url: url, bundleID: nil)
        // Reads the icon now, not while the notch opens
        DispatchQueue.global(qos: .utility).async { _ = app.icon }
        save(Self.adding(url.path, to: apps.map(\.url.path)))
    }

    private func save(_ paths: [String]) {
        UserDefaults.standard.set(paths, forKey: Self.key)
        apps = paths.map { DockApp(url: URL(fileURLWithPath: $0), bundleID: nil) }
    }
}

struct RecentAppsView: View {
    private static let icon = 34.0, gap = 8.0, columns = 3

    @ObservedObject private var recent = RecentApps.shared
    @State private var isHoveringClear = false

    var body: some View {
        if !recent.apps.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Button { withAnimation(Motion.glide) { recent.clear() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(isHoveringClear ? 1 : 0.6))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(.white.opacity(isHoveringClear ? 0.2 : 0.1)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .onHover { hovering in withAnimation(Motion.pop) { isHoveringClear = hovering } }
                .help("ล้างแอปล่าสุด")
                .accessibilityLabel("ล้างแอปล่าสุด")
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(Self.icon), spacing: Self.gap), count: Self.columns),
                    alignment: .leading, spacing: Self.gap
                ) {
                    ForEach(Array(recent.apps.enumerated()), id: \.element.id) { index, app in
                        RecentAppIcon(app: app, size: Self.icon).arrives(index)
                    }
                }
                // Two rows high also with fewer apps, so the button stays where it is
                .frame(height: 2 * Self.icon + Self.gap, alignment: .top)
                .animation(Motion.glide, value: recent.apps.map(\.id))
            }
            .frame(width: Double(Self.columns) * (Self.icon + Self.gap) - Self.gap)
            .frame(maxHeight: .infinity)
            .transition(.opacity)
        }
    }
}

private struct RecentAppIcon: View {
    let app: DockApp
    let size: Double
    @State private var isHovering = false

    var body: some View {
        Button {
            // Also brings back the windows of an app that is already open, as the Dock does
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        } label: {
            Image(nsImage: app.icon)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .scaleEffect(isHovering ? 1.14 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(Motion.pop) { isHovering = hovering } }
        .help(app.name)
        .accessibilityLabel(app.name)
    }
}
