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
    var name: String { look.name }
    var icon: NSImage { look.icon }

    private final class Look: Sendable {
        let name: String
        let icon: NSImage
        init(_ url: URL) {
            name = FileManager.default.displayName(atPath: url.path)
            icon = Self.drawn(NSWorkspace.shared.icon(forFile: url.path))
        }

        /// Draws the icon now, at the largest size the page shows. Otherwise that waits until it is on screen.
        private static func drawn(_ icon: NSImage) -> NSImage {
            let pixels = Int(DockWave.slot * (1 + DockWave.growth) * 2)
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return icon }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
            NSGraphicsContext.restoreGraphicsState()
            let image = NSImage(size: NSSize(width: pixels, height: pixels))
            image.addRepresentation(bitmap)
            return image
        }
    }

    /// Looking up names and icons takes a few frames, which showed as a stutter when the page opened.
    /// shortcut: an app updated with a new icon keeps the old one until the notch restarts, clear this if that matters
    private static let looks = NSCache<NSString, Look>()

    private var look: Look {
        if let known = Self.looks.object(forKey: url.path as NSString) { return known }
        let look = Look(url)
        Self.looks.setObject(look, forKey: url.path as NSString)
        return look
    }

    /// Looks the apps up ahead of time, so the first opening is smooth too.
    @MainActor static func prepare() {
        _ = RunningApps.shared
        let recent = RecentApps.shared.apps
        DispatchQueue.global(qos: .utility).async {
            let installed = ["/Applications", "/Applications/Utilities"].flatMap { (try? contents(of: URL(fileURLWithPath: $0))) ?? [] }
            for app in [finder] + saved("persistent-apps") + recent + installed.map({ DockApp(url: $0, bundleID: nil) }) { _ = app.look }
        }
    }

    /// What is in a folder. The apps of macOS and those installed for one person are kept elsewhere, and are added to `/Applications`.
    static func contents(of folder: URL) throws -> [URL] {
        func items(_ folder: URL) throws -> [URL] {
            try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: .skipsHiddenFiles)
        }
        let path = folder.path
        var found = try items(folder)
        if path == "/Applications" || path.hasPrefix("/Applications/") {
            // Safari is updated on its own, so it has a place of its own
            for root in ["/System", "/System/Cryptexes/App/System", NSHomeDirectory()] {
                found += (try? items(URL(fileURLWithPath: root + path))) ?? []
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.lastPathComponent).inserted }
    }

    static let finder = DockApp(url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), bundleID: "com.apple.finder")

    static func saved(_ key: String) -> [DockApp] {
        pinned(in: CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? [])
    }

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

    /// Keeps the app in the Dock, before the app at `next` or else last. The Dock reads its settings only as it starts.
    func pin(before next: URL?) {
        Self.updateDock { Self.pinning(self, before: next, in: $0) }
    }

    /// Removes the app from the Dock's pinned apps. The app itself stays in its folder (such as /Applications).
    func unpin() {
        Self.updateDock { Self.unpinning(self, in: $0) }
    }

    private static func updateDock(_ transform: ([[String: Any]]) -> [[String: Any]]) {
        let dock = "com.apple.dock" as CFString, key = "persistent-apps" as CFString
        CFPreferencesAppSynchronize(dock)
        // Without the old ones, writing would lose them
        guard let tiles = CFPreferencesCopyAppValue(key, dock) as? [[String: Any]] else { return NSSound.beep() }
        CFPreferencesSetAppValue(key, transform(tiles) as CFArray, dock)
        guard CFPreferencesAppSynchronize(dock) else { return NSSound.beep() }
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/killall"), arguments: ["Dock"])
    }

    private func matches(_ tile: [String: Any]) -> Bool {
        Self.pinned(in: [tile]).contains { $0.url == url || (bundleID != nil && $0.bundleID == bundleID) }
    }

    /// The Dock's settings with the app added, or moved when it was there already.
    static func pinning(_ app: DockApp, before next: URL?, in tiles: [[String: Any]]) -> [[String: Any]] {
        let place = next.flatMap { next in tiles.firstIndex { pinned(in: [$0]).first?.url == next } } ?? tiles.count
        var data: [String: Any] = [
            "file-data": ["_CFURLString": app.url.absoluteString, "_CFURLStringType": 15], "file-label": app.name,
        ]
        data["bundle-identifier"] = app.bundleID
        let tile = tiles.first(where: app.matches) ?? ["tile-type": "file-tile", "tile-data": data]
        return tiles[..<place].filter { !app.matches($0) } + [tile] + tiles[place...].filter { !app.matches($0) }
    }

    /// The Dock's settings with the app removed, keeping every other entry intact.
    static func unpinning(_ app: DockApp, in tiles: [[String: Any]]) -> [[String: Any]] {
        tiles.filter { !app.matches($0) }
    }
}

/// The open apps. Asking macOS about them takes most of a frame, so that happens away from the main thread.
@MainActor
final class RunningApps: ObservableObject {
    static let shared = RunningApps()

    struct App {
        let url: URL
        let bundleID: String?
        /// Whether it belongs in the Dock.
        let isRegular: Bool
        let path: String
        let process: NSRunningApplication
    }

    @Published private(set) var apps: [App] = []
    private var changes: AnyCancellable?

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        changes = center.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: center.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .map { _ in }
            .prepend(())
            // One at a time, so an older answer never replaces a newer one
            .receive(on: DispatchQueue(label: "running-apps", qos: .userInitiated))
            .map { _ in
                NSWorkspace.shared.runningApplications.compactMap { app in
                    app.bundleURL.map {
                        App(url: $0, bundleID: app.bundleIdentifier, isRegular: app.activationPolicy == .regular,
                            path: $0.resolvingSymlinksInPath().path, process: app)
                    }
                }
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.apps = $0 }
    }
}

/// The cells an open folder is laid out in.
enum FolderGrid {
    static let cell = CGSize(width: 72, height: 64)

    private static func columns(in width: Double) -> Int { max(1, Int(width / cell.width)) }

    static func rows(for count: Int, in width: Double) -> Int {
        (count + columns(in: width) - 1) / columns(in: width)
    }

    /// Which cell is at a point, counted from the first. There may be nothing in it.
    static func index(at point: CGPoint, in width: Double) -> Int? {
        guard point.x >= 0, point.x < width, point.y >= 0 else { return nil }
        let columns = columns(in: width)
        return Int(point.y / cell.height) * columns + min(columns - 1, Int(point.x / width * Double(columns)))
    }
}

/// Icons grow near the pointer and push the others aside. The spot under the pointer itself never moves,
/// so the icon being pointed at does not slide away.
enum DockWave {
    /// Room for one icon. Smaller when there are too many for the screen.
    static let slot = 76.0
    static let growth = 0.4
    static let reach = 150.0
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
        var processes: [NSRunningApplication] = []
        var isRunning: Bool { !processes.isEmpty }
        var startsGroup = false
        var isFolder = false
        let open: () -> Void
    }

    /// Told how many icons there are and whether they are a folder's, to make room for them.
    /// The last is the height of what drops out below the bar.
    let onCount: (_ count: Int, _ isFolder: Bool, _ drop: Double) -> Void
    /// Reads an app's open windows. Nil without the permission to do so.
    let windows: (_ process: pid_t, _ isBrowser: Bool) async -> [OpenWindow]?
    let goTo: (_ process: NSRunningApplication, _ window: Int, _ tab: Int?) -> Void
    /// What System Settings calls the page with the permission.
    let permissionPage: String
    let askPermission: (_ app: NSRunningApplication, _ opensSettings: Bool) -> Void
    /// macOS's own question comes up by itself only once each time the notch is started.
    private static var hasAsked = false
    /// The folders opened one inside the other. Empty shows the Dock.
    @State private var folders: [URL] = []
    @ObservedObject private var running = RunningApps.shared
    @State private var tiles: [Tile] = []
    @State private var pointer: Double?
    @State private var pointedAt: URL?
    /// Opens and closes the windows a moment after the pointer came to an icon, so passing by does nothing.
    @State private var hover: Task<Void, Never>?
    /// The app whose windows are shown below the bar.
    @State private var shown: WindowDrop?
    /// The app being dragged from a folder or from the bar, and the pointer with it. Places are the window's, as the notch changes size on the way.
    @State private var dragged: Tile?
    @State private var draggedFromBar = false
    @State private var dragPoint = CGPoint.zero
    @State private var isOverBack = false
    @State private var area = CGRect.zero
    @State private var grid = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Not a group: the drag has to outlive the folder it began in
        ZStack(alignment: .top) {
            if folders.isEmpty {
                VStack(spacing: 0) {
                    bar
                    if let shown {
                        WindowDropView(drop: shown, onOpen: open, onPick: pick, permissionPage: permissionPage) {
                            askPermission(shown.process, true)
                        }
                        .frame(height: shown.height)
                        .transition(.drift(y: -16))
                    }
                }
                .transition(.drift(x: -70))
            } else { folder.transition(.drift(x: 70)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
        .overlay(alignment: .topLeading) {
            if let dragged {
                VStack(spacing: 4) {
                    Image(nsImage: dragged.icon)
                        .resizable()
                        .frame(width: 56, height: 56)
                        .scaleEffect(willUnpin ? 0.86 : 1)
                        .opacity(willUnpin ? 0.85 : 1)
                        .shadow(color: .black.opacity(0.6), radius: 8, y: 4)
                    if willUnpin {
                        Text("เอาออก")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.red.opacity(0.85), in: Capsule())
                    }
                }
                .animation(Motion.pop, value: willUnpin)
                .position(x: dragPoint.x - area.minX, y: dragPoint.y - area.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        // Before the buttons, so letting go does not open the app
        .highPriorityGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { drag(from: $0.startLocation, to: $0.location) }
                .onEnded { _ in drop() })
        .onAppear(perform: reload)
        .onChange(of: running.apps.map(\.process.processIdentifier)) { reload() }
        .onDisappear { hover?.cancel() }
    }

    // MARK: - Dragging apps to pin, reorder, or unpin

    private func cell(at point: CGPoint) -> Int? {
        guard !folders.isEmpty, area.contains(point) else { return nil }
        return FolderGrid.index(at: CGPoint(x: point.x - grid.minX, y: point.y - grid.minY), in: grid.width)
    }

    private func barIndex(at point: CGPoint) -> Int? {
        guard folders.isEmpty, area.contains(point), !tiles.isEmpty else { return nil }
        let (slot, start) = barLayout(in: area.width)
        let index = Int(((point.x - area.minX - start) / slot).rounded(.down))
        return tiles.indices.contains(index) ? index : nil
    }

    private func drag(from start: CGPoint, to point: CGPoint) {
        if dragged == nil {
            if !folders.isEmpty {
                // The first cell is the way back
                guard let index = cell(at: start), tiles.indices.contains(index - 1),
                      tiles[index - 1].id.pathExtension == "app" else { return }
                dragged = tiles[index - 1]
                draggedFromBar = false
            } else {
                // Pinned apps on the bar (after Finder) can be reordered or dragged off to unpin
                let end = tiles.firstIndex(where: \.startsGroup) ?? tiles.count
                guard let index = barIndex(at: start), index >= 1, index < end,
                      tiles[index].id.pathExtension == "app" else { return }
                dragged = tiles[index]
                draggedFromBar = true
                pointer = nil
                hover?.cancel()
                show(nil)
            }
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { dragPoint = point }
        guard !folders.isEmpty, (cell(at: point) == 0) != isOverBack else { return }
        isOverBack.toggle()
        hover?.cancel()
        guard isOverBack else { return }
        hover = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { show([]) }
        }
    }

    /// The folder icon (such as Applications) that a dragged bar app is held over.
    private var unpinFolderIndex: Int? {
        guard dragged != nil, draggedFromBar, let index = barIndex(at: dragPoint), tiles[index].isFolder else { return nil }
        return index
    }

    /// Whether letting go now removes the dragged app from the pinned bar.
    private var willUnpin: Bool {
        guard dragged != nil, draggedFromBar else { return false }
        return unpinFolderIndex != nil || !area.contains(dragPoint)
    }

    /// Which icon of the bar the dragged app would come before. Only among those kept in the Dock, and after Finder.
    private var dropIndex: Int? {
        guard dragged != nil, folders.isEmpty, !willUnpin, area.contains(dragPoint),
              let end = tiles.firstIndex(where: \.startsGroup) else { return nil }
        let (slot, start) = barLayout(in: area.width)
        return min(max(1, Int(((dragPoint.x - area.minX - start) / slot).rounded())), end)
    }

    private func drop() {
        hover?.cancel()
        withAnimation(Motion.glide) {
            if let dragged {
                let app = DockApp(url: dragged.id, bundleID: Bundle(url: dragged.id)?.bundleIdentifier)
                if willUnpin {
                    app.unpin()
                    reload()
                } else if let index = dropIndex {
                    let currentIndex = draggedFromBar ? tiles.firstIndex(where: { $0.id == dragged.id }) : nil
                    // Skip rewriting the Dock if dropped back onto its own spot
                    if currentIndex != index && currentIndex != index - 1 {
                        // Past the last one kept there is none to come before
                        app.pin(before: tiles[index].startsGroup ? nil : tiles[index].id)
                        reload()
                    }
                }
            }
            dragged = nil
            draggedFromBar = false
            isOverBack = false
        }
    }

    // MARK: - The windows of an app

    private func point(at tile: Tile?, middle: Double) {
        guard tile?.id != pointedAt else { return }
        pointedAt = tile?.id
        hover?.cancel()
        // Nothing: the pointer may be on its way down to the windows
        guard let tile, tile.id != shown?.app else { return }
        hover = Task {
            // Longer to change than to open, as the way down can lead over the next icon
            try? await Task.sleep(for: .milliseconds(shown == nil ? 220 : 450))
            guard !Task.isCancelled else { return }
            let next = await drop(of: tile, middle: middle)
            guard !Task.isCancelled else { return }
            show(next)
            if let next, next.windows == nil, !Self.hasAsked {
                Self.hasAsked = true
                askPermission(next.process, false)
            }
        }
    }

    /// Nil when there is nothing to choose from.
    private func drop(of tile: Tile, middle: Double) async -> WindowDrop? {
        guard let process = tile.processes.first else { return nil }
        let isBrowser = WindowDrop.browsers.contains(process.bundleIdentifier ?? "")
        let found = await windows(process.processIdentifier, isBrowser)
        if found == nil && !isBrowser { return nil }
        let drop = WindowDrop(app: tile.id, process: process, windows: found, middle: middle)
        return drop.hasChoice ? drop : nil
    }

    private func show(_ drop: WindowDrop?) {
        guard drop != nil || shown != nil else { return }
        withAnimation(Motion.glide) { shown = drop }
        onCount(tiles.count, false, drop?.height ?? 0)
    }

    private func open(_ window: Int) {
        guard var drop = shown, drop.open != window else { return }
        drop.open = window
        show(drop)
    }

    private func pick(_ window: Int, _ tab: Int?) {
        guard let process = shown?.process else { return }
        show(nil)
        goTo(process, window, tab)
    }

    private var folder: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: FolderGrid.cell.width), spacing: 0)], spacing: 0) {
                    cell("กลับ", action: { show(folders.dropLast()) }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(isOverBack ? 0.5 : 0.14), in: RoundedRectangle(cornerRadius: 10))
                            // Fills up over the second it takes to go back
                            .animation(isOverBack ? .linear(duration: 1) : Motion.pop, value: isOverBack)
                    }
                    .id("back")
                    ForEach(tiles) { tile in
                        cell(tile.name, isRunning: tile.isRunning, action: tile.open) {
                            Image(nsImage: tile.icon).resizable().scaledToFit()
                        }
                        .contextMenu { menu(tile) }
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { grid = $0 }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            // The way back may be scrolled out of reach
            .onChange(of: dragged?.id) { if dragged != nil { withAnimation(Motion.glide) { scroll.scrollTo("back") } } }
        }
    }

    private func cell(
        _ name: String, isRunning: Bool = false, action: @escaping () -> Void, @ViewBuilder icon: () -> some View
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                icon().frame(width: 42, height: 42)
                HStack(spacing: 3) {
                    if isRunning { Circle().fill(.white.opacity(0.8)).frame(width: 4, height: 4) }
                    Text(name).lineLimit(1)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: FolderGrid.cell.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(FolderCellStyle())
        .help(name)
        .accessibilityLabel(name)
        .accessibilityValue(isRunning ? "เปิดอยู่" : "")
    }

    /// Like the Dock, the icons shrink when there are many.
    private func barLayout(in width: Double) -> (slot: Double, start: Double) {
        let slot = min(DockWave.slot, (width - 2 * DockWave.push) / Double(max(tiles.count, 1)))
        return (slot, (width - slot * Double(tiles.count)) / 2)
    }

    private var bar: some View {
        GeometryReader { geometry in
            let (slot, start) = barLayout(in: geometry.size.width)
            let gap = dropIndex
            HStack(spacing: 0) {
                ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                    let distance = pointer.map { start + (Double(index) + 0.5) * slot - $0 }
                    let wave = reduceMotion ? nil : distance
                    let isTargetFolder = unpinFolderIndex == index
                    let scale = isTargetFolder ? 1.18 : (wave.map(DockWave.scale) ?? 1)
                    button(tile, slot: slot, scale: scale, isPointedAt: isTargetFolder || (distance.map { abs($0) <= slot / 2 } ?? false))
                        .opacity(draggedFromBar && dragged?.id == tile.id ? 0.25 : 1)
                        .offset(x: gap.map { (index < $0 ? -0.5 : 0.5) * slot } ?? wave.map(DockWave.shift) ?? 0)
                        .arrives(index)
                }
            }
            // Lower than the middle, for the name above
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard dragged == nil else { return }
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    if case .active(let location) = phase { pointer = location.x } else { pointer = nil }
                }
                let index = pointer.map { Int((($0 - start) / slot).rounded(.down)) }
                point(at: index.flatMap { tiles.indices.contains($0) ? tiles[$0] : nil }, middle: start + (Double(index ?? 0) + 0.5) * slot)
            }
        }
    }

    private func button(_ tile: Tile, slot: Double, scale: Double, isPointedAt: Bool) -> some View {
        Button(action: tile.open) {
            Image(nsImage: tile.icon)
                .resizable()
                .scaledToFit()
                .frame(width: slot * 0.9, height: slot * 0.9)
                .scaleEffect(scale)
                .frame(width: slot, height: slot)
                .contentShape(Rectangle().scale(scale))
        }
        .buttonStyle(PressStyle())
        .contextMenu { menu(tile) }
        .accessibilityLabel(tile.name)
        .accessibilityValue(tile.isRunning ? "เปิดอยู่" : "")
        .overlay(alignment: .top) {
            Text(tile.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .offset(y: -16 - slot * (scale - 1) / 2)
                .opacity(isPointedAt ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            Circle()
                .fill(.white.opacity(0.8))
                .frame(width: 4, height: 4)
                .offset(y: 6 + slot * (scale - 1) / 2)
                .opacity(tile.isRunning ? 1 : 0)
        }
        .overlay(alignment: .leading) {
            if tile.startsGroup {
                Capsule().fill(.white.opacity(0.25)).frame(width: 1, height: slot * 0.8)
            }
        }
    }

    @ViewBuilder
    private func menu(_ tile: Tile) -> some View {
        Button("เปิด", action: tile.open)
        // Finder has to stay open, and the notch cannot close itself this way
        if tile.isRunning, tile.id != DockApp.finder.url, !tile.processes.contains(.current) {
            Divider()
            // Lets the app ask about unsaved work first
            Button("ปิดแอป") { tile.processes.forEach { $0.terminate() } }
            Button("บังคับปิด", role: .destructive) { tile.processes.forEach { $0.forceTerminate() } }
        }
    }

    private func show(_ path: [URL]) {
        withAnimation(Motion.glide) {
            pointer = nil
            shown = nil
            folders = path
            reload()
        }
    }

    private func reload() {
        guard let folder = folders.last else { return showDock() }
        // Finder can say why a folder does not open
        guard let items = try? DockApp.contents(of: folder) else {
            NSWorkspace.shared.open(folder)
            return show(folders.dropLast())
        }
        tiles = items.map { url in
            let item = DockApp(url: url, bundleID: nil)
            let path = url.resolvingSymlinksInPath().path
            let processes = running.apps.filter { $0.path == path }.map(\.process)
            let kind = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isFolder = kind?.isDirectory == true && kind?.isPackage != true
            return Tile(id: url, name: item.name, icon: item.icon, processes: processes) {
                if isFolder { show(folders + [url]) } else { NSWorkspace.shared.open(url) }
            }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // One more for the way back
        onCount(tiles.count + 1, true, 0)
    }

    private func showDock() {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        // Without these settings, the running apps are still shown
        let kept = [DockApp.finder] + DockApp.saved("persistent-apps")
        let open = running.apps.filter(\.isRegular)
        let keptIDs = Set(kept.compactMap(\.bundleID))
        let others = open.map { DockApp(url: $0.url, bundleID: $0.bundleID) }.filter { $0.bundleID.map { !keptIDs.contains($0) } ?? true }

        var seen = Set<URL>()
        tiles = (kept + others).filter { seen.insert($0.url).inserted }.map { app in
            let processes = open.filter { $0.url == app.url || ($0.bundleID != nil && $0.bundleID == app.bundleID) }.map(\.process)
            return Tile(id: app.url, name: app.name, icon: app.icon, processes: processes) {
                // Also brings back the windows of an app that is already open, as the Dock does
                NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        tiles += DockApp.saved("persistent-others").filter { seen.insert($0.url).inserted }.map { folder in
            Tile(id: folder.url, name: folder.name, icon: folder.icon, isFolder: true) { show([folder.url]) }
        }
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        tiles.append(Tile(id: trash, name: "ถังขยะ", icon: NSImage(named: NSImage.trashEmptyName) ?? NSImage()) {
            NSWorkspace.shared.open(trash)
        })
        let firstOther = tiles.firstIndex { tile in !kept.contains { $0.url == tile.id } } ?? tiles.count - 1
        tiles[firstOther].startsGroup = true
        if let process = shown?.process, process.isTerminated { shown = nil }
        onCount(tiles.count, false, shown?.height ?? 0)
    }
}

private struct FolderCellStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(isHovering ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 10))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(Motion.pop, value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
