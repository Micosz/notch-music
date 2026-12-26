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
        case failed(YouTubeMusicFailure)
    }

    @Published private(set) var status: Status = .loading
    @Published private(set) var songs: [YouTubeMusicSong] = []
    @Published private(set) var currentID: Int?
    @Published private(set) var isPlaying = false

    /// The computer whose player this controls.
    @Published private(set) var device: YouTubeMusicConfiguration
    /// Whether that player has let this Mac in before.
    @Published private(set) var isAllowed: Bool
    /// Bumped by the connect button.
    @Published private(set) var attempt = 0

    private var httpClient: YouTubeMusicHTTPClient
    private var authManager: YouTubeMusicAuthManager
    /// Bumped by every command so an answer requested before it is not shown after it.
    private var revision = 0
    /// The player empties its queue for a moment while it loads another one.
    private var isStarting = false
    /// Since the notch was opened or the player was lost.
    private var isFirstAnswer = true

    private init() {
        let device = YouTubeMusicDevice.configuration()
        self.device = device
        isAllowed = UserDefaults.standard.bool(forKey: device.allowedKey)
        httpClient = YouTubeMusicHTTPClient(baseURL: device.baseURL)
        authManager = .shared(for: device)
    }

    /// Whether there may be a player to ask. Another computer's apps cannot be seen from here.
    var isAvailable: Bool {
        device.isRemote || NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == device.bundleIdentifier }
    }

    /// Pressed by the user, so the player may ask whether to let this Mac in.
    func connect() {
        Task {
            await authManager.askAgain()
            attempt += 1
        }
    }

    /// Picks the computer that plays. The other one goes quiet, and neither starts by itself.
    func playOnPC(_ isOnPC: Bool) {
        UserDefaults.standard.set(isOnPC, forKey: YouTubeMusicDevice.playsOnPCKey)
        followDevice()
    }

    /// Nil forgets the PC and goes back to this Mac.
    func setPCAddress(_ address: String?) {
        UserDefaults.standard.set(address, forKey: YouTubeMusicDevice.addressKey)
        if address == nil { UserDefaults.standard.set(false, forKey: YouTubeMusicDevice.playsOnPCKey) }
        followDevice()
    }

    private func followDevice() {
        let next = YouTubeMusicDevice.configuration()
        guard next != device else { return }
        // Only with a saved approval, or the player would ask for one just to be paused
        if isAllowed && isAvailable {
            let (client, auth) = (httpClient, authManager)
            Task { _ = try? await client.sendCommand(endpoint: "/pause", token: auth.authenticate()) }
        }
        device = next
        isAllowed = UserDefaults.standard.bool(forKey: next.allowedKey)
        httpClient = YouTubeMusicHTTPClient(baseURL: next.baseURL)
        authManager = .shared(for: next)
        revision += 1
        (songs, currentID, isPlaying, status) = ([], nil, false, .loading)
        attempt = 0
        // Picking the PC is asking to connect to it
        if next.isRemote { connect() }
        NotificationCenter.default.post(name: .mediaControllerChanged, object: nil)
    }

    /// Runs while Home is visible. On this Mac it stops at the first failure: each new try may show an approval prompt.
    func poll() async {
        status = songs.isEmpty ? .loading : .ready
        isFirstAnswer = true
        repeat {
            await refresh()
            try? await Task.sleep(for: .seconds(2))
        } while !Task.isCancelled && keepsPolling
        // So reopening the notch does not ask again; the button does
        if !Task.isCancelled { attempt = 0 }
    }

    private var keepsPolling: Bool {
        if case .failed(let failure) = status { failure.keepsTrying(onPC: device.isRemote) } else { true }
    }

    func play(_ song: YouTubeMusicSong) async {
        let target = device
        currentID = song.id
        await send("/queue", method: "PATCH", body: ["index": song.id])
        // Picking a song while paused should start it, but not on a computer picked meanwhile
        if !isPlaying && target == device { await send("/play") }
    }

    /// Replaces the queue, like pressing play on it in YouTube Music. Returns once the new queue is here.
    func start(videoID: String?, playlistID: String?, params: String? = nil) async {
        isStarting = true
        defer { isStarting = false }
        let before = songs
        var body: [String: String] = [:]
        body["videoId"] = videoID
        body["playlistId"] = playlistID
        body["params"] = params
        await send("/watch", body: body)
        await refresh { self.songs != before }
    }

    /// Plays a song now and keeps the rest of the queue after it.
    func playKeepingQueue(_ song: YouTubeMusicSong) async {
        guard let videoID = song.videoID, videoID != currentVideoID else { return }
        guard currentID != nil else { return await start(videoID: videoID, playlistID: nil) }
        let count = songs.count
        let target = device
        await send("/queue", body: ["videoId": videoID, "insertPosition": "INSERT_AFTER_CURRENT_VIDEO"])
        await refresh { self.songs.count > count }
        guard target == device, songs.count > count, let current = songs.firstIndex(where: { $0.id == currentID }),
              songs.indices.contains(current + 1) else { return }
        await play(songs[current + 1])
    }

    var currentVideoID: String? { songs.first { $0.id == currentID }?.videoID }

    /// Runs a request with the saved approval. Pages use it to load themselves.
    func load<T>(_ request: (YouTubeMusicHTTPClient, String) async throws -> T) async throws -> T {
        try await withToken(request)
    }

    /// The player answers before it has changed its queue, so look again for a few seconds.
    private func refresh(until isDone: () -> Bool) async {
        for _ in 0..<10 where !isDone() && status == .ready {
            try? await Task.sleep(for: .milliseconds(400))
            await refresh()
        }
    }

    private func send(_ endpoint: String, method: String = "POST", body: (any Codable & Sendable)? = nil) async {
        revision += 1
        let target = device
        do {
            _ = try await withToken { try await $0.sendCommand(endpoint: endpoint, method: method, body: body, token: $1) }
            // The player needs a moment before it reports the new song
            try? await Task.sleep(for: .milliseconds(400))
            await refresh()
        } catch {
            if target == device { fail(with: error) }
        }
    }

    private func refresh() async {
        let startedAt = revision
        do {
            let (newSongs, playing) = try await withToken { client, token in
                let songs = try await client.getQueue(token: token)
                // No song loaded answers with an empty body, which is simply "not playing"
                let song = try? await client.getPlaybackInfo(token: token)
                return (songs, song.map { !$0.isPaused } ?? false)
            }
            guard startedAt == revision, !Task.isCancelled, !(isStarting && newSongs.isEmpty) else { return }
            if songs != newSongs { songs = newSongs }
            currentID = newSongs.first(where: \.isCurrent)?.id
            isPlaying = playing
            status = .ready
            if !isAllowed {
                setAllowed(true)
                // Lets the music manager start listening to the player as well
                NotificationCenter.default.post(name: .mediaControllerChanged, object: nil)
            } else if isFirstAnswer {
                // It may still be waiting to try again
                NotificationCenter.default.post(name: .youTubeMusicCameBack, object: nil)
            }
            isFirstAnswer = false
        } catch {
            if startedAt == revision { fail(with: error) }
        }
    }

    private func withToken<T>(_ request: (YouTubeMusicHTTPClient, String) async throws -> T) async throws -> T {
        // Both of the same computer, also when another is picked meanwhile
        let (httpClient, authManager) = (httpClient, authManager)
        let hadToken = await authManager.currentToken != nil
        do {
            return try await request(httpClient, authManager.authenticate())
        } catch YouTubeMusicError.authenticationRequired where hadToken {
            // The saved token expired. A denied prompt has no saved token, so it is not asked twice.
            await authManager.invalidateToken()
            return try await request(httpClient, authManager.authenticate())
        }
    }

    private func setAllowed(_ allowed: Bool) {
        UserDefaults.standard.set(allowed, forKey: device.allowedKey)
        if isAllowed != allowed { isAllowed = allowed }
    }

    private func fail(with error: Error) {
        guard !Task.isCancelled else { return }
        // The whole error can hold the address with the name that gets this Mac in without a question
        NSLog("[YouTubeMusicQueue] \(error.localizedDescription)")
        isFirstAnswer = true
        let failure = YouTubeMusicFailure(error)
        if failure == .notAllowed { setAllowed(false) }
        status = .failed(failure)
    }
}

extension EnvironmentValues {
    /// Opens an artist's page next to the queue. Nil while there is no queue to show it with.
    @Entry var openArtist: ((YouTubeMusicArtist) -> Void)?
}

/// Home with the queue's covers on the right. Hovering the covers turns the whole page into the full queue.
struct QueueHomeView<Content: View>: View {
    /// Home's own content; receives whether the queue is taking the space on the right.
    @ViewBuilder let content: (Bool) -> Content

    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var covers
    @State private var isExpanded = false
    /// The artist picked in Home, whose page the queue opens with.
    @State private var homeArtist: YouTubeMusicArtist?
    /// The covers rise once per opening. Coming back from the queue they fly instead.
    @State private var hasArrived = false
    @State private var isInside = false
    @State private var isOnList = false
    @State private var hoverTask: Task<Void, Never>?

    private var hasSongs: Bool { queue.status == .ready && !queue.songs.isEmpty }

    var body: some View {
        let isRunning = queue.isAvailable
        let showsPage = isExpanded && isRunning && hasSongs
        ZStack {
            if showsPage {
                QueuePage(namespace: covers, artist: homeArtist, isFromHome: homeArtist != nil, onHome: { setExpanded(false, after: 0) }) {
                    // From the artist's name in Home the pointer starts beside the list, which is not leaving it
                    let isLeaving = !$0 && (isOnList || homeArtist == nil)
                    isOnList = $0
                    if isLeaving { leaveList() }
                }
                .transition(.opacity)
            } else {
                HStack(alignment: .top, spacing: 15) {
                    content(isRunning && showsSide)
                        .environment(\.openArtist, isRunning && hasSongs ? { setExpanded(true, after: 0, artist: $0) } : nil)
                    if isRunning { side }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Up to the notch's edge, so the pointer can run past the icons on the right
        .padding(.trailing, showsPage ? -QueuePage.edge : 0)
        .contentShape(Rectangle())
        .onHover {
            isInside = $0
            if !$0 { leaveList() }
        }
        .animation(.smooth, value: hasSongs)
        .onChange(of: showsPage) { _, isShown in
            withAnimation(animation) { vm.resize(to: isShown ? QueueNotchSize.list : vm.pageSize) }
        }
        // Comes after the next page has appeared, and the apps page has set its own size by then
        .onDisappear { if BoringViewCoordinator.shared.currentView != .dock { vm.resize(to: vm.pageSize) } }
        .task(id: "\(queue.attempt) \(queue.device.baseURL)") {
            if isRunning && (queue.isAllowed || queue.attempt > 0) { await queue.poll() }
        }
    }

    private var animation: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.48, dampingFraction: 0.74) }
    private var isFailed: Bool { if case .failed = queue.status { true } else { false } }
    private var showsSide: Bool { hasSongs || isFailed || (!queue.isAllowed && queue.attempt == 0) }

    @ViewBuilder
    private var side: some View {
        if case .failed(let failure) = queue.status {
            let (title, hint) = failure.message(onPC: queue.device.isRemote)
            // While it goes on trying by itself there is nothing to press
            message(title, hint, button: failure.keepsTrying(onPC: queue.device.isRemote) ? nil : "ลองใหม่")
        } else if hasSongs {
            QueueCoverGrid(namespace: covers, arrives: !hasArrived) { setExpanded(true, after: 0) }
                // A short wait, so just passing over the covers does not open the queue
                .onHover { if $0 { setExpanded(true, after: 120) } else if !isExpanded { hoverTask?.cancel() } }
        } else if showsSide {
            message("คิวเพลง YouTube Music", "ดูและเลือกเพลงจากตรงนี้", button: "เชื่อมต่อ")
        }
    }

    /// Back to Home once the pointer is off the list. Outside the page it gets longer, as a fast one may have overshot.
    private func leaveList() {
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !isInside { try? await Task.sleep(for: .milliseconds(QueueNotchSize.grace - 250)) }
            guard !Task.isCancelled, !isOnList else { return }
            withAnimation(animation) { isExpanded = false }
        }
    }

    private func setExpanded(_ expanded: Bool, after milliseconds: Int, artist: YouTubeMusicArtist? = nil) {
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            withAnimation(animation) {
                isExpanded = expanded
                if expanded { (hasArrived, homeArtist, isOnList) = (true, artist, false) }
            }
        }
    }

    private func message(_ title: String, _ hint: String, button: String?) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            Text(hint).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            HStack(spacing: 6) {
                if let button { Button(button) { queue.connect() } }
                if queue.device.isRemote { Button("เล่นที่ Mac") { queue.playOnPC(false) } }
            }
            .controlSize(.small)
            .padding(.top, 2)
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
    let arrives: Bool
    let action: () -> Void
    @ObservedObject private var queue = YouTubeMusicQueue.shared

    var body: some View {
        let current = queue.songs.firstIndex { $0.id == queue.currentID } ?? 0
        let songs = queue.songs.dropFirst(max(0, min(current, queue.songs.count - Self.count))).prefix(Self.count)
        Button(action: action) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(52), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    QueueCover(url: song.artworkURL, size: 52, id: song.id, namespace: namespace)
                        .opacity(song.id == queue.currentID ? 1 : 0.7)
                        .arrives(index + 3, isEnabled: arrives)
                }
            }
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(Motion.glide, value: queue.currentID)
        .accessibilityLabel("เปิดคิวเพลง")
    }
}

/// The current song next to the queue, the "listen again" shelf, search, an artist, or an album or playlist.
private struct QueuePage: View {
    /// The empty part of the open notch to the right of its content.
    static let edge = cornerRadiusInsets.opened.top + 12

    let namespace: Namespace.ID
    @State var artist: YouTubeMusicArtist?
    /// Whether going back from the artist leads to Home.
    @State var isFromHome: Bool
    let onHome: () -> Void
    /// Whether the pointer is on the list or its icons.
    let onHoverList: (Bool) -> Void
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @State private var tab: QueueTab = .queue
    /// The open album or playlist, also while an artist opened from it is shown.
    @State private var list: YouTubeMusicPick?
    @State private var hoverTask: Task<Void, Never>?
    @State private var isStarting = false
    @State private var hoveredTab: QueueTab?
    @State private var goesForward = true
    @Namespace private var highlight

    var body: some View {
        // The icons stay at the top, so they do not move away from the pointer when the height changes
        HStack(alignment: .top, spacing: 0) {
            nowPlaying
                .frame(width: 150)
                .padding(.trailing, 16)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onHover { if $0 { onHoverList(false) } }
            HStack(alignment: .top, spacing: 0) {
                // On top of each other, so the pages pass without pushing one another
                ZStack {
                    page
                        .id(artist?.id ?? list?.listID ?? tab.label)
                        .transition(.asymmetric(
                            insertion: .drift(y: goesForward ? 44 : -44), removal: .drift(y: goesForward ? -44 : 44)))
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(isStarting ? 0.4 : 1)
                    .allowsHitTesting(!isStarting)
                    // Back from past the edge without crossing the icons again
                    .onHover { if $0, hoveredTab != nil { withAnimation(Motion.pop) { hoveredTab = nil } } }
                rail
            }
            // Scrolling here must not count as the swipe that closes the notch
            .contentShape(Rectangle())
            .onHover {
                vm.isHoveringQueue = $0
                onHoverList($0)
            }
            .onDisappear { vm.isHoveringQueue = false }
        }
    }

    @ViewBuilder
    private var page: some View {
        if let artist {
            SongsPage(
                title: artist.name, note: "เพลงยอดนิยม", ifEmpty: "ไม่มีเพลงยอดนิยม",
                request: { try await $0.popularSongs(ofArtist: artist.id, token: $1) },
                onBack: { if isFromHome { onHome() } else if let list { open(list) } else { show(tab) } },
                onPlay: { start(videoID: $0.videoID, playlistID: $0.playlistID) }
            )
        } else if let list {
            SongsPage(
                title: list.title, ifEmpty: "ไม่มีรายชื่อเพลงให้ดู",
                request: { try await $0.songs(of: list, token: $1) },
                onBack: { show(tab) },
                onPlayAll: { start(videoID: list.videoID, playlistID: list.playlistID, params: list.params) },
                onArtist: open,
                onPlay: { start(videoID: $0.videoID, playlistID: $0.playlistID) }
            )
        } else {
            switch tab {
            case .queue: QueueList(namespace: namespace, onArtist: open)
            case .again: ListenAgainPage(onArtist: open, onList: open) { start(videoID: $0.videoID, playlistID: $0.playlistID, params: $0.params) }
            case .search: SearchPage(onArtist: open)
            }
        }
    }

    private var rail: some View {
        VStack(spacing: 0) {
            ForEach(QueueTab.allCases, id: \.self) { item in
                let isSelected = item == tab && isTabItself
                Button { show(item) } label: {
                    Image(systemName: item.icon)
                        .font(.system(size: 15, weight: .medium))
                        .symbolEffect(.bounce, value: isSelected)
                        .scaleEffect(hoveredTab == item ? 1.2 : 1)
                        .foregroundStyle(.white.opacity(isSelected ? 1 : hoveredTab == item ? 0.8 : 0.5))
                        .frame(width: 36, height: 38)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: highlight)
                            }
                        }
                        // Much more to aim at than the icon shows, without gaps in between
                        .padding(.leading, 14)
                        .padding(.trailing, Self.edge)
                        .frame(height: 54)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help(item.label)
                .accessibilityLabel(item.label)
                .arrives(2 + (QueueTab.allCases.firstIndex(of: item) ?? 0) * 2)
                .onHover { isHovering in
                    // Shot past the edge: still this icon, until the pointer comes back or the notch closes
                    let pointer = NSEvent.mouseLocation
                    if !isHovering, let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }),
                       QueueNotchSize.isOvershoot(pointer, on: screen.frame) { return }
                    // The next icon may report the pointer before this one lets go of it
                    guard isHovering || hoveredTab == item else { return }
                    withAnimation(Motion.pop) { hoveredTab = isHovering ? item : nil }
                    hoverTask?.cancel()
                    guard isHovering, item != tab || !isTabItself else { return }
                    // A short wait, so crossing the icons does not switch pages or take the keyboard
                    hoverTask = Task {
                        try? await Task.sleep(for: .milliseconds(200))
                        if !Task.isCancelled { show(item) }
                    }
                }
            }
        }
    }

    /// Whether the tab's own page is shown, not one opened from it.
    private var isTabItself: Bool { artist == nil && list == nil }

    private func show(_ item: QueueTab) {
        let order = QueueTab.allCases
        goesForward = isTabItself && (order.firstIndex(of: item) ?? 0) >= (order.firstIndex(of: tab) ?? 0)
        withAnimation(Motion.glide) {
            (artist, list) = (nil, nil)
            isFromHome = false
            tab = item
            vm.resize(to: item == .again ? QueueNotchSize.covers : QueueNotchSize.list)
        }
    }

    private func open(_ newArtist: YouTubeMusicArtist) {
        goesForward = true
        withAnimation(Motion.glide) {
            artist = newArtist
            vm.resize(to: QueueNotchSize.list)
        }
    }

    private func open(_ newList: YouTubeMusicPick) {
        // Back from an artist it is already there
        goesForward = artist == nil
        withAnimation(Motion.glide) {
            (artist, list) = (nil, newList)
            vm.resize(to: QueueNotchSize.list)
        }
    }

    private func start(videoID: String?, playlistID: String?, params: String? = nil) {
        isStarting = true
        Task {
            await queue.start(videoID: videoID, playlistID: playlistID, params: params)
            isStarting = false
            show(.queue)
        }
    }

    private var nowPlaying: some View {
        let song = queue.songs.first { $0.id == queue.currentID }
        // Beside the shelf it is one more card in the row: same size, same top, words in the same place
        let isCard = tab == .again && isTabItself
        let size = isCard ? PickCard.size : 140
        return VStack(alignment: isCard ? .leading : .center, spacing: isCard ? 5 : 10) {
            QueueCover(url: song?.artworkURL, size: size, id: song?.id ?? -1, namespace: namespace)
                .tilts(cornerRadius: size * 0.16)
            ZStack {
                Text(song?.title ?? "")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                    .help(song?.title ?? "")
                    .id(song?.id)
                    .transition(.asymmetric(insertion: .drift(x: 24), removal: .drift(x: -24)))
            }
            .arrives(3)
            if isCard {
                Text(song?.artist ?? "").font(.system(size: 10)).lineLimit(1).foregroundStyle(.white.opacity(0.6))
                    .padding(.top, -3)
                    .transition(.opacity)
            }
        }
        .frame(width: size)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCard ? .topLeading : .center)
        .animation(Motion.glide, value: song?.id)
    }
}

private enum QueueTab: CaseIterable {
    case queue, again, search

    var icon: String {
        switch self {
        case .queue: "music.note.list"
        case .again: "arrow.counterclockwise"
        case .search: "magnifyingglass"
        }
    }

    var label: String {
        switch self {
        case .queue: "คิว"
        case .again: "ฟังอีกครั้ง"
        case .search: "ค้นหา"
        }
    }
}

private struct QueueList: View {
    let namespace: Namespace.ID
    let onArtist: (YouTubeMusicArtist) -> Void
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    /// Starts at the current song. Later song changes leave it alone, so they never pull the list away from the user.
    @State private var scrolledID = YouTubeMusicQueue.shared.currentID
    @Namespace private var highlight

    var body: some View {
        let first = scrolledID ?? queue.currentID ?? 0
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 2) {
                ForEach(queue.songs) { song in
                    QueueRow(
                        song: song,
                        isCurrent: song.id == queue.currentID,
                        isPlayed: song.id < (queue.currentID ?? 0),
                        namespace: namespace,
                        highlight: highlight,
                        order: abs(song.id - first),
                        onArtist: onArtist
                    ) { Task { await queue.play(song) } }
                }
            }
            .scrollTargetLayout()
            .animation(Motion.glide, value: queue.currentID)
        }
        .scrollPosition(id: $scrolledID, anchor: .center)
    }
}

struct QueueRow: View {
    let song: YouTubeMusicSong
    let isCurrent: Bool
    var isPlayed = false
    var namespace: Namespace.ID?
    /// Lets the light behind the current song glide to the next one.
    var highlight: Namespace.ID?
    var order = 0
    /// Nil on the artist's own page, which shows play counts instead of the name.
    var onArtist: ((YouTubeMusicArtist) -> Void)?
    let action: () -> Void
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @State private var isHovering = false
    @State private var isHoveringArtist = false
    @Namespace private var unmatched

    var body: some View {
        HStack(spacing: 10) {
            QueueCover(url: song.artworkURL, size: 28, id: song.id, namespace: isCurrent ? nil : namespace)
                .scaleEffect(isHovering ? 1.12 : 1)
                // In the queue the cover flies in from the grid by itself
                .arrives(order, isEnabled: namespace == nil)
            VStack(alignment: .leading, spacing: 1) {
                Text(song.title).font(.system(size: 12, weight: isCurrent ? .semibold : .medium)).foregroundStyle(.white)
                subtitle.font(.system(size: 11))
            }
            .lineLimit(1)
            .offset(x: isHovering ? 3 : 0)
            .arrives(order)
            Spacer(minLength: 4)
            if isCurrent {
                Image(systemName: queue.isPlaying ? "speaker.wave.3.fill" : "pause.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.variableColor.iterative.reversing, isActive: queue.isPlaying)
                    .font(.system(size: 11)).foregroundStyle(.pink)
                    .transition(.bloom())
            }
            Text(song.length).font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 9).fill(.white.opacity(isHovering && !isCurrent ? 0.08 : 0))
            if isCurrent {
                RoundedRectangle(cornerRadius: 9)
                    .fill(LinearGradient(colors: [.pink.opacity(0.32), .white.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
                    .matchedGeometryEffect(id: "current", in: highlight ?? unmatched)
            }
        }
        .animation(Motion.pop, value: isHovering)
        .contentShape(Rectangle())
        // Not a Button: the artist inside is one, and nested buttons do not both get clicks
        .onTapGesture(perform: action)
        .accessibilityAction(named: "เล่น", action)
        .opacity(isPlayed && !isHovering ? 0.45 : 1)
        .onHover { isHovering = $0 }
        .help(song.title)
        .sinksAtScrollEdges()
    }

    @ViewBuilder
    private var subtitle: some View {
        if let onArtist, let artistID = song.artistID {
            Button { onArtist(YouTubeMusicArtist(id: artistID, name: song.artist)) } label: {
                Text(song.artist).underline(isHoveringArtist).foregroundStyle(.white.opacity(isHoveringArtist ? 1 : 0.6))
            }
            .buttonStyle(.plain)
            .onHover { isHoveringArtist = $0 }
        } else {
            Text(onArtist == nil ? song.plays ?? song.artist : song.artist).foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct QueueCover: View {
    let url: URL?
    let size: CGFloat
    var id = -1
    /// Covers of the same song in one namespace fly between the grid and the page.
    var namespace: Namespace.ID?

    /// Decoded covers, ready at once so they do not blink while they fly.
    private static let cache = NSCache<NSURL, NSImage>()
    @Namespace private var unmatched
    @State private var loaded: NSImage?

    var body: some View {
        Color.white.opacity(0.1)
            .overlay {
                if let image = url.flatMap({ Self.cache.object(forKey: $0 as NSURL) }) ?? loaded {
                    Image(nsImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.16))
            .matchedGeometryEffect(id: id, in: namespace ?? unmatched)
            .frame(width: size, height: size)
            .task(id: url) {
                loaded = nil
                guard let url, Self.cache.object(forKey: url as NSURL) == nil,
                      let data = try? await ImageService.shared.fetchImageData(from: url),
                      let image = NSImage(data: data) else { return }
                Self.cache.setObject(image, forKey: url as NSURL)
                withAnimation(.smooth) { loaded = image }
            }
    }
}
