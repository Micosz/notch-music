//
//  BrightnessView.swift
//  boringNotch
//
//  One long brightness slider for every display.
//

import AppKit
import SwiftUI

@MainActor
final class DisplayBrightness: ObservableObject {
    static let shared = DisplayBrightness()

    struct Display: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
        let isBuiltIn: Bool
        /// Whether macOS controls its backlight. Others are dimmed by darkening the picture.
        let hasBacklight: Bool
        /// From 0 to 1.
        var level: Double
    }

    @Published private(set) var displays: [Display] = []
    var isDragging = false
    private var waiting: [CGDirectDisplayID: Double] = [:]
    private var isSending = false

    private init() {
        reapply()
        // macOS forgets the darkened picture when displays change or wake up
        let changes = [
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification),
        ]
        for (center, name) in changes {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    // The displays need a moment before they accept it
                    try? await Task.sleep(for: .seconds(1))
                    self.reapply()
                }
            }
        }
    }

    func refresh() async {
        var found: [Display] = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let backlight = await XPCHelperClient.shared.currentScreenBrightness(of: id)
            guard let level = backlight.map(Double.init) ?? SoftwareDimming.level(of: id) else { continue }
            found.append(Display(
                id: id, name: isBuiltIn ? "จอ Mac" : screen.localizedName, isBuiltIn: isBuiltIn,
                hasBacklight: backlight != nil, level: level))
        }
        guard !isDragging, !isSending, !Task.isCancelled, found != displays else { return }
        displays = found
    }

    func set(_ level: Double, for id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        displays[index].level = level
        if displays[index].hasBacklight {
            waiting[id] = level
            sendWaiting()
        } else {
            SoftwareDimming.set(level, for: id)
            UserDefaults.standard.set(level, forKey: Self.key(id))
        }
    }

    /// Sends only the newest level, so the display keeps up with a quick drag.
    private func sendWaiting() {
        guard !isSending else { return }
        isSending = true
        Task {
            while let (id, level) = waiting.popFirst() {
                _ = await XPCHelperClient.shared.setScreenBrightness(Float(level), of: id)
            }
            isSending = false
        }
    }

    private func reapply() {
        SoftwareDimming.forgetOriginals()
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let level = UserDefaults.standard.object(forKey: Self.key(id)) as? Double else { continue }
            SoftwareDimming.set(level, for: id)
        }
    }

    /// Display ids change between restarts, the UUID does not.
    private static func key(_ id: CGDirectDisplayID) -> String {
        let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        return "softwareBrightness.\(uuid ?? String(id))"
    }
}

/// Darkens the picture through the display's color table, for displays whose backlight the Mac cannot reach.
@MainActor
enum SoftwareDimming {
    /// The lowest level stays readable, or the slider could not be found again.
    static let darkest = 0.1

    static func level(of id: CGDirectDisplayID) -> Double? {
        table(of: id).map { min(max((Double($0.peak) - darkest) / (1 - darkest), 0), 1) }
    }

    /// Every level scales the same table, or the colors would wear off with each change.
    private static var originals: [CGDirectDisplayID: (channels: [[CGGammaValue]], peak: Float)] = [:]

    static func forgetOriginals() { originals = [:] }

    static func set(_ level: Double, for id: CGDirectDisplayID) {
        guard let table = originals[id] ?? table(of: id) else { return }
        originals[id] = table
        let scale = Float(darkest + (1 - darkest) * min(max(level, 0), 1)) / table.peak
        let channels = table.channels.map { $0.map { min($0 * scale, 1) } }
        CGSetDisplayTransferByTable(id, UInt32(channels[0].count), channels[0], channels[1], channels[2])
    }

    private static func table(of id: CGDirectDisplayID) -> (channels: [[CGGammaValue]], peak: Float)? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 0 else { return nil }
        var red = [CGGammaValue](repeating: 0, count: Int(capacity)), green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &red, &green, &blue, &count) == .success, count > 0 else { return nil }
        let channels = [red, green, blue].map { Array($0.prefix(Int(count))) }
        let peak = channels.compactMap { $0.max() }.max() ?? 0
        return peak > 0.01 ? (channels, peak) : nil
    }
}

struct BrightnessView: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var brightness = DisplayBrightness.shared

    var body: some View {
        ScrollView {
            VStack(spacing: BrightnessNotchSize.spacing) {
                ForEach(Array(brightness.displays.enumerated()), id: \.element.id) { index, display in
                    BrightnessRow(display: display).arrives(index * 2)
                }
            }
            .padding(.top, BrightnessNotchSize.top)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A display was connected or removed while the page is open
        .onChange(of: brightness.displays.count) {
            guard BoringViewCoordinator.shared.currentView == .brightness else { return }
            withAnimation(Motion.glide) { vm.resizeToPage() }
        }
        .task {
            // Also follows the keyboard and automatic brightness
            while !Task.isCancelled {
                await brightness.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { brightness.isDragging = false }
    }
}

private struct BrightnessRow: View {
    let display: DisplayBrightness.Display
    @State private var isDragging = false
    @State private var lastDragged = Date.distantPast

    var body: some View {
        let level = Binding { display.level } set: { DisplayBrightness.shared.set($0, for: display.id) }
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                Text(display.name).lineLimit(1)
                Spacer()
                Text("\(Int((display.level * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            HStack(spacing: 10) {
                Image(systemName: "sun.min.fill").foregroundStyle(.white.opacity(0.5))
                CustomSlider(
                    value: level, range: 0...1, color: .yellow, thickness: 12,
                    dragging: $isDragging, lastDragged: $lastDragged)
                    .frame(height: 28)
                    .accessibilityRepresentation { Slider(value: level) { Text("ความสว่าง \(display.name)") } }
                Image(systemName: "sun.max.fill")
                    .foregroundStyle(.yellow.opacity(0.4 + 0.6 * display.level))
                    .scaleEffect(0.85 + 0.35 * display.level)
            }
            .font(.system(size: 13))
        }
        .frame(height: BrightnessNotchSize.rowHeight)
        .onChange(of: isDragging) { DisplayBrightness.shared.isDragging = isDragging }
    }
}
