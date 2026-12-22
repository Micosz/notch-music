//
//  QueueView.swift
//  boringNotch
//

import AppKit
import SwiftUI

/// Reads and controls the YouTube Music queue on its own, so it works with any selected music source.
@MainActor
final class YouTubeMusicQueue: ObservableObject {
    static let shared = YouTubeMusicQueue()

    enum Status: Equatable {
        case loading, ready
        case failed(title: String, hint: String)
    }

    @Published private(set) var status: Status = .loading
    @Published private(set) var songs: [YouTubeMusicQueueItem] = []
    @Published private(set) var currentID: Int?
    @Published private(set) var isPlaying = false

    private let httpClient = YouTubeMusicHTTPClient(baseURL: YouTubeMusicConfiguration.default.baseURL)
    private lazy var authManager = YouTubeMusicAuthManager(httpClient: httpClient)
    /// Bumped by every command so an answer requested before it is not shown after it.
    private var revision = 0

    static var isAppRunning: Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == YouTubeMusicConfiguration.default.bundleIdentifier
        }
    }

    /// Set after the first success, so opening the notch never shows YouTube Music's approval prompt by surprise.
    static let connectedKey = "youTubeMusicQueueConnected"

    /// Runs while Home is visible. Stops at the first failure: each new try may show an approval prompt.
    func poll() async {
        status = songs.isEmpty ? .loading : .ready
        repeat {
            await refresh()
            try? await Task.sleep(for: .seconds(2))
        } while !Task.isCancelled && status == .ready
    }

    func play(_ song: YouTubeMusicQueueItem) async {
        currentID = song.id
        await send("/queue", method: "PATCH", body: ["index": song.id])
        // Picking a song while paused should start it
        if !isPlaying { await send("/play") }
    }

    private func send(_ endpoint: String, method: String = "POST", body: [String: Int]? = nil) async {
        revision += 1
        do {
            _ = try await withToken { try await self.httpClient.sendCommand(endpoint: endpoint, method: method, body: body, token: $0) }
            // The player needs a moment before it reports the new song
            try? await Task.sleep(for: .milliseconds(400))
            await refresh()
        } catch {
            fail(with: error)
        }
    }

    private func refresh() async {
        let startedAt = revision
        do {
            let (newSongs, playing) = try await withToken { token in
                let songs = try await self.httpClient.getQueue(token: token)
                // No song loaded answers with an empty body, which is simply "not playing"
                let song = try? await self.httpClient.getPlaybackInfo(token: token)
                return (songs, song.map { !$0.isPaused } ?? false)
            }
            guard startedAt == revision, !Task.isCancelled else { return }
            if songs != newSongs { songs = newSongs }
            currentID = newSongs.first(where: \.isCurrent)?.id
            isPlaying = playing
            status = .ready
            UserDefaults.standard.set(true, forKey: Self.connectedKey)
        } catch {
            fail(with: error)
        }
    }

    private func withToken<T>(_ request: (String) async throws -> T) async throws -> T {
        let hadToken = await authManager.currentToken != nil
        do {
            return try await request(authManager.authenticate())
        } catch YouTubeMusicError.authenticationRequired where hadToken {
            // The saved token expired. A denied prompt has no saved token, so it is not asked twice.
            await authManager.invalidateToken()
            return try await request(authManager.authenticate())
        }
    }

    private func fail(with error: Error) {
        guard !Task.isCancelled else { return }
        NSLog("[YouTubeMusicQueue] \(error)")
        if case YouTubeMusicError.authenticationRequired = error {
            UserDefaults.standard.set(false, forKey: Self.connectedKey)
            status = .failed(title: "ยังไม่ได้รับอนุญาต", hint: "กดลองใหม่ แล้วเลือกอนุญาตในหน้าต่างของ YouTube Music")
        } else if (error as? URLError)?.code == .timedOut {
            status = .failed(title: "กำลังรอคำตอบจาก YouTube Music", hint: "กดอนุญาตในหน้าต่างที่ขึ้นมา แล้วกดลองใหม่")
        } else {
            status = .failed(title: "เชื่อมต่อ YouTube Music ไม่ได้", hint: "เปิด Plugins → API Server ในแอป YouTube Music")
        }
    }
}

/// Home with the queue's covers on the right. Hovering the covers turns the whole page into the full queue.
struct QueueHomeView<Content: View>: View {
    /// Home's own content; receives whether the queue is taking the space on the right.
    @ViewBuilder let content: (Bool) -> Content

    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @AppStorage(YouTubeMusicQueue.connectedKey) private var isConnected = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var covers
    @State private var attempt = 0
    @State private var isExpanded = false
    @State private var hoverTask: Task<Void, Never>?

    private var hasSongs: Bool { queue.status == .ready && !queue.songs.isEmpty }

    var body: some View {
        let isRunning = YouTubeMusicQueue.isAppRunning
        ZStack {
            if isExpanded && isRunning && hasSongs {
                QueuePage(namespace: covers) { setExpanded(false, after: 100) }.transition(.opacity)
            } else {
                HStack(alignment: .top, spacing: 15) {
                    content(isRunning && showsSide)
                    if isRunning { side }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { if !$0 { setExpanded(false, after: 150) } }
        .animation(.smooth, value: hasSongs)
        .task(id: attempt) {
            if isRunning && (isConnected || attempt > 0) { await queue.poll() }
        }
    }

    private var isFailed: Bool { if case .failed = queue.status { true } else { false } }
    private var showsSide: Bool { hasSongs || isFailed || (!isConnected && attempt == 0) }

    @ViewBuilder
    private var side: some View {
        if case .failed(let title, let hint) = queue.status {
            message(title, hint, button: "ลองใหม่")
        } else if hasSongs {
            QueueCoverGrid(namespace: covers) { setExpanded(true, after: 0) }
                // A short wait, so just passing over the covers does not open the queue
                .onHover { if $0 { setExpanded(true, after: 120) } else if !isExpanded { hoverTask?.cancel() } }
        } else if showsSide {
            message("คิวเพลง YouTube Music", "ดูและเลือกเพลงจากตรงนี้", button: "เชื่อมต่อ")
        }
    }

    private func setExpanded(_ expanded: Bool, after milliseconds: Int) {
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.82)) {
                isExpanded = expanded
            }
        }
    }

    private func message(_ title: String, _ hint: String, button: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            Text(hint).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            Button(button) { attempt += 1 }.controlSize(.small).padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .frame(width: QueueCoverGrid.width)
        .frame(maxHeight: .infinity)
    }
}

/// The current song and the ones after it, covers only.
private struct QueueCoverGrid: View {
    static let width: CGFloat = 172
    private static let count = 6

    let namespace: Namespace.ID
    let action: () -> Void
    @ObservedObject private var queue = YouTubeMusicQueue.shared

    var body: some View {
        let current = queue.songs.firstIndex { $0.id == queue.currentID } ?? 0
        let songs = queue.songs.dropFirst(max(0, min(current, queue.songs.count - Self.count))).prefix(Self.count)
        Button(action: action) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(52), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
                ForEach(songs) { song in
                    QueueCover(song: song, size: 52, namespace: namespace)
                        .opacity(song.id == queue.currentID ? 1 : 0.7)
                }
            }
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.smooth, value: queue.currentID)
        .accessibilityLabel("เปิดคิวเพลง")
    }
}

/// The current song next to the full list.
private struct QueuePage: View {
    let namespace: Namespace.ID
    /// The pointer moved off the list, onto the current song.
    let onLeaveList: () -> Void
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    /// Starts at the current song. Later song changes leave it alone, so they never pull the list away from the user.
    @State private var scrolledID = YouTubeMusicQueue.shared.currentID

    var body: some View {
        HStack(spacing: 0) {
            nowPlaying
                .frame(width: 150)
                .frame(maxHeight: .infinity)
                .padding(.trailing, 16)
                .contentShape(Rectangle())
                .onHover { if $0 { onLeaveList() } }
            list
        }
    }

    private var nowPlaying: some View {
        let song = queue.songs.first { $0.id == queue.currentID }
        return VStack(spacing: 6) {
            QueueCover(song: song, size: 88, namespace: namespace)
            Text(song?.title ?? "")
                .font(.system(size: 12, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                .help(song?.title ?? "")
        }
    }

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 2) {
                ForEach(queue.songs) { song in
                    QueueRow(
                        song: song,
                        isCurrent: song.id == queue.currentID,
                        isPlayed: song.id < (queue.currentID ?? 0),
                        isPlaying: queue.isPlaying,
                        namespace: namespace
                    ) { Task { await queue.play(song) } }
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $scrolledID, anchor: .center)
        // Scrolling the list must not count as the swipe that closes the notch
        .onHover { vm.isHoveringQueue = $0 }
        .onDisappear { vm.isHoveringQueue = false }
    }
}

private struct QueueRow: View {
    let song: YouTubeMusicQueueItem
    let isCurrent: Bool
    let isPlayed: Bool
    let isPlaying: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                QueueCover(song: song, size: 28, namespace: isCurrent ? nil : namespace)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.system(size: 12, weight: isCurrent ? .semibold : .medium)).foregroundStyle(.white)
                    Text(song.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if isCurrent {
                    Image(systemName: isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                        .font(.system(size: 11)).foregroundStyle(.pink)
                } else {
                    Text(song.length).font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(isCurrent ? 0.16 : isHovering ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isPlayed && !isHovering ? 0.45 : 1)
        .onHover { isHovering = $0 }
        .help(song.title)
    }
}

private struct QueueCover: View {
    let song: YouTubeMusicQueueItem?
    let size: CGFloat
    /// Covers of the same song in one namespace fly between the grid and the page.
    let namespace: Namespace.ID?

    /// Decoded covers, ready at once so they do not blink while they fly.
    private static let cache = NSCache<NSURL, NSImage>()
    @Namespace private var unmatched
    @State private var loaded: NSImage?

    var body: some View {
        let url = song?.artworkURL
        Color.white.opacity(0.1)
            .overlay {
                if let image = url.flatMap({ Self.cache.object(forKey: $0 as NSURL) }) ?? loaded {
                    Image(nsImage: image).resizable().scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.16))
            .matchedGeometryEffect(id: song?.id ?? -1, in: namespace ?? unmatched)
            .frame(width: size, height: size)
            .task(id: url) {
                loaded = nil
                guard let url, Self.cache.object(forKey: url as NSURL) == nil,
                      let data = try? await ImageService.shared.fetchImageData(from: url),
                      let image = NSImage(data: data) else { return }
                Self.cache.setObject(image, forKey: url as NSURL)
                loaded = image
            }
    }
}
