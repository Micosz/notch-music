//
//  DockView.swift
//  boringNotch
//
//  The apps of the macOS Dock, inside the notch.
//

import AppKit
import Combine
import SwiftUI

struct DockApp: Identifiable {
    let url: URL
    let bundleID: String?
    var id: URL { url }
    var name: String { FileManager.default.displayName(atPath: url.path) }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    /// The apps or folders kept in the Dock, read from the Dock's own settings. Entries it cannot read are skipped.
    static func pinned(in tiles: [[String: Any]]) -> [DockApp] {
        tiles.compactMap { tile in
            guard let data = tile["tile-data"] as? [String: Any] else { return nil }
            let bundleID = data["bundle-identifier"] as? String
            let saved = ((data["file-data"] as? [String: Any])?["_CFURLString"] as? String).flatMap(URL.init(string:))
            // An app that has moved since is still found by its identifier
            guard let url = saved.flatMap({ FileManager.default.fileExists(atPath: $0.path) ? $0 : nil })
                ?? bundleID.flatMap(NSWorkspace.shared.urlForApplication(withBundleIdentifier:)) else { return nil }
            return DockApp(url: url, bundleID: bundleID)
        }
    }
}

/// Icons grow near the pointer and push the others aside. The spot under the pointer itself never moves,
/// so the icon being pointed at does not slide away.
enum DockWave {
    static let growth = 0.5
    static let reach = 110.0
    /// The furthest an icon is pushed.
    static let push = growth * reach / 2

    static func scale(at distance: Double) -> Double {
        abs(distance) < reach ? 1 + growth / 2 * (1 + cos(.pi * distance / reach)) : 1
    }

    /// The growth added up between the pointer and the icon.
    static func shift(at distance: Double) -> Double {
        abs(distance) < reach
            ? growth / 2 * (distance + reach / .pi * sin(.pi * distance / reach))
            : distance < 0 ? -push : push
    }
}

struct DockView: View {
    private struct Tile: Identifiable {
        let id: URL
        let name: String
        let icon: NSImage
        var isRunning = false
        var startsGroup = false
        let open: () -> Void
    }

    @State private var tiles: [Tile] = []
    @State private var pointer: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            // Like the Dock, the icons shrink when there are many
            let slot = min(56, (geometry.size.width - 2 * DockWave.push) / Double(max(tiles.count, 1)))
            let start = (geometry.size.width - slot * Double(tiles.count)) / 2
            HStack(spacing: 0) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                    let distance = pointer.map { start + (Double(index) + 0.5) * slot - $0 }
                    let wave = reduceMotion ? nil : distance
                    let scale = wave.map(DockWave.scale) ?? 1
                    button(tile, slot: slot, scale: scale, isPointedAt: distance.map { abs($0) <= slot / 2 } ?? false)
                        .offset(x: wave.map(DockWave.shift) ?? 0)
                        .arrives(index)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    if case .active(let location) = phase { pointer = location.x } else { pointer = nil }
                }
            }
        }
        .onAppear(perform: reload)
        .onReceive(changes(NSWorkspace.didLaunchApplicationNotification)) { _ in reload() }
        .onReceive(changes(NSWorkspace.didTerminateApplicationNotification)) { _ in reload() }
    }

    private func button(_ tile: Tile, slot: Double, scale: Double, isPointedAt: Bool) -> some View {
        Button(action: tile.open) {
            Image(nsImage: tile.icon)
                .resizable()
                .scaledToFit()
                .frame(width: slot * 0.9, height: slot * 0.9)
                .scaleEffect(scale, anchor: .bottom)
                .frame(width: slot, height: slot)
                .contentShape(Rectangle().scale(scale, anchor: .bottom))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(tile.name)
        .accessibilityValue(tile.isRunning ? "เปิดอยู่" : "")
        .overlay(alignment: .top) {
            Text(tile.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .offset(y: -18 - slot * (scale - 1))
                .opacity(isPointedAt ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            Circle()
                .fill(.white.opacity(0.8))
                .frame(width: 4, height: 4)
                .offset(y: 8)
                .opacity(tile.isRunning ? 1 : 0)
        }
        .overlay(alignment: .leading) {
            if tile.startsGroup {
                Capsule().fill(.white.opacity(0.25)).frame(width: 1, height: slot * 0.8)
            }
        }
    }

    private func changes(_ name: Notification.Name) -> some Publisher<Notification, Never> {
        NSWorkspace.shared.notificationCenter.publisher(for: name).receive(on: DispatchQueue.main)
    }

    private func reload() {
        let dock = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(dock)
        // Without these settings, the running apps are still shown
        func saved(_ key: String) -> [DockApp] {
            DockApp.pinned(in: CFPreferencesCopyAppValue(key as CFString, dock) as? [[String: Any]] ?? [])
        }
        let finder = DockApp(url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), bundleID: "com.apple.finder")
        let kept = [finder] + saved("persistent-apps")
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let runningIDs = Set(running.compactMap(\.bundleIdentifier))
        let keptIDs = Set(kept.compactMap(\.bundleID))
        let others = running.compactMap { app in
            app.bundleURL.map { DockApp(url: $0, bundleID: app.bundleIdentifier) }
        }.filter { $0.bundleID.map { !keptIDs.contains($0) } ?? true }

        var seen = Set<URL>()
        tiles = (kept + others).filter { seen.insert($0.url).inserted }.map { app in
            Tile(id: app.url, name: app.name, icon: app.icon, isRunning: app.bundleID.map(runningIDs.contains) ?? true) {
                // Also brings back the windows of an app that is already open, as the Dock does
                NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        // Folders such as Applications open in Finder
        tiles += saved("persistent-others").filter { seen.insert($0.url).inserted }.map { folder in
            Tile(id: folder.url, name: folder.name, icon: folder.icon) { NSWorkspace.shared.open(folder.url) }
        }
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        tiles.append(Tile(id: trash, name: "ถังขยะ", icon: NSImage(named: NSImage.trashEmptyName) ?? NSImage()) {
            NSWorkspace.shared.open(trash)
        })
        let firstOther = tiles.firstIndex { tile in !kept.contains { $0.url == tile.id } } ?? tiles.count - 1
        tiles[firstOther].startsGroup = true
    }
}
