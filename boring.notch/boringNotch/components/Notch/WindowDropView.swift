//
//  WindowDropView.swift
//  boringNotch
//
//  An app's windows as boxes side by side, below the bar of apps. Pointing at a browser's box drops its tabs below as a list.
//

import AppKit
import SwiftUI

/// What drops out below an app's icon.
struct WindowDrop {
    static let browsers: Set<String> = [
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "org.chromium.Chromium",
        "app.zen-browser.zen", "org.mozilla.firefox", "com.apple.Safari",
    ]
    static let box = 84.0, boxWidth = 236.0, row = 34.0, between = 8.0, above = 10.0, below = 6.0
    static let mostRows = 6
    static let tallest = box + above + Double(mostRows) * row + below

    /// The app's place in the bar.
    let app: URL
    let process: NSRunningApplication
    /// Nil without the permission to read them.
    let windows: [OpenWindow]?
    /// The middle of the app's icon.
    let middle: Double
    /// The window whose tabs are shown. With one window there is nothing to choose first.
    var open: Int?

    init(app: URL, process: NSRunningApplication, windows: [OpenWindow]?, middle: Double) {
        (self.app, self.process, self.windows, self.middle) = (app, process, windows, middle)
        open = windows?.count == 1 ? 0 : nil
    }

    /// Whether a tab, or a window whose tabs are hidden, is on YouTube's page of this video, such as "(3) Title - YouTube".
    static func showsYouTube(_ title: String, in windows: [OpenWindow]) -> Bool {
        // Pages can have more spaces in the title than the tab shows
        let words = { (text: String) in text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let page = words(title) + " - YouTube"
        return windows.flatMap { [$0.title] + $0.tabs.map(\.name) }.contains { name in
            // The browser may add its own name or that the tab makes sound
            words(name).replacing(#/^\(\d+\+?\) /#, with: "").hasPrefix(page)
        }
    }

    var hasChoice: Bool {
        guard let windows else { return true }
        return windows.count > 1 || windows.first?.tabs.isEmpty == false
    }

    var tabs: [OpenTab] { open.flatMap { windows?[$0].tabs } ?? [] }
    var listHeight: Double { Double(min(tabs.count, Self.mostRows)) * Self.row }
    var height: Double { Self.box + Self.below + (tabs.isEmpty ? 0 : Self.above + listHeight) }

    /// Under the icon, as far as the sides of the notch allow.
    func place(in width: Double) -> (x: Double, width: Double) {
        let count = Double(max(windows?.count ?? 1, 1))
        let wanted = min(width, max(count * Self.boxWidth, windows?.contains { !$0.tabs.isEmpty } == false ? 0 : 440))
        return (min(max(middle - wanted / 2, 0), width - wanted), wanted)
    }
}

struct WindowDropView: View {
    let drop: WindowDrop
    let onOpen: (_ window: Int) -> Void
    let onPick: (_ window: Int, _ tab: Int?) -> Void
    let permissionPage: String
    let onAllow: () -> Void
    @State private var hover: Task<Void, Never>?

    var body: some View {
        GeometryReader { geometry in
            let place = drop.place(in: geometry.size.width)
            VStack(spacing: WindowDrop.above) {
                HStack(spacing: WindowDrop.between) {
                    if let windows = drop.windows {
                        ForEach(Array(windows.enumerated()), id: \.offset) { index, window in
                            box(index, window).arrives(index)
                        }
                    } else {
                        permission
                    }
                }
                .frame(height: WindowDrop.box)
                if let open = drop.open, !drop.tabs.isEmpty { list(open).id(open) }
            }
            .frame(width: place.width)
            .offset(x: place.x)
        }
        .foregroundStyle(.white)
        // Another app's windows arrive anew
        .id(drop.app)
        .onDisappear { hover?.cancel() }
    }

    private func box(_ index: Int, _ window: OpenWindow) -> some View {
        Button { onPick(index, nil) } label: {
            VStack(alignment: .leading) {
                HStack {
                    Text("หน้าต่าง \(index + 1)")
                    Spacer(minLength: 0)
                    if !window.tabs.isEmpty { Text("\(window.tabs.count) แท็บ") }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(window.tabs.first(where: \.isCurrent)?.name ?? window.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(drop.open == index ? 0.24 : 0.11), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isInside in
            hover?.cancel()
            guard isInside else { return }
            // A moment later, so passing by does nothing
            hover = Task {
                try? await Task.sleep(for: .milliseconds(drop.open == nil ? 90 : 160))
                if !Task.isCancelled { onOpen(index) }
            }
        }
    }

    private func list(_ window: Int) -> some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(drop.tabs.enumerated()), id: \.offset) { index, tab in
                        Button { onPick(window, index) } label: {
                            HStack(spacing: 11) {
                                Circle().fill(.white.opacity(tab.isCurrent ? 1 : 0.28)).frame(width: 6, height: 6)
                                Text(tab.name).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 13, weight: tab.isCurrent ? .semibold : .regular))
                            .padding(.horizontal, 13)
                            .frame(height: WindowDrop.row)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TabRowStyle())
                        .accessibilityValue(tab.isCurrent ? "เปิดอยู่" : "")
                        .arrives(index)
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { if let current = drop.tabs.firstIndex(where: \.isCurrent) { scroller.scrollTo(current) } }
        }
        .frame(height: drop.listHeight)
    }

    private var permission: some View {
        Button(action: onAllow) {
            VStack(alignment: .leading, spacing: 4) {
                Text("เลือกหน้าต่างกับแท็บจากตรงนี้ได้").font(.system(size: 13, weight: .medium))
                Text("กดเพื่อไปที่ \(permissionPage) ใน System Settings แล้วเปิดให้ Boring Notch ใช้กับ \(drop.process.localizedName ?? "แอปนี้")")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TabRowStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.white.opacity(isHovering ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 10))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.pop, value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
