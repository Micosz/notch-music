//
//  QueueBrowseView.swift
//  boringNotch
//
//  The pages next to the queue: listen again, search, artists, albums and playlists.
//

import SwiftUI

private enum Loading<Value> {
    case loading, failed(String), loaded(Value)

    static func from(_ request: () async throws -> Value) async -> Self {
        do {
            return .loaded(try await request())
        } catch YouTubeMusicError.httpError(404) {
            return .failed("ต้องใช้ YouTube Music ตัวที่เพิ่มคำสั่งแล้ว")
        } catch {
            NSLog("[QueueBrowseView] \(error.localizedDescription)")
            return .failed("โหลดไม่สำเร็จ")
        }
    }
}

private struct LoadingView<Value, Content: View>: View {
    let state: Loading<Value>
    @ViewBuilder let content: (Value) -> Content

    private var isLoading: Bool { if case .loading = state { true } else { false } }

    var body: some View {
        Group {
            switch state {
            case .loading: WaveLoader().transition(.bloom())
            case .failed(let message): Text(message).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).transition(.bloom())
            case .loaded(let value): content(value).transition(.opacity)
            }
        }
        .animation(.smooth, value: isLoading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Listen again

struct ListenAgainPage: View {
    let onArtist: (YouTubeMusicArtist) -> Void
    let onList: (YouTubeMusicPick) -> Void
    let onPlay: (YouTubeMusicPick) -> Void
    /// Kept between visits, so the shelf is there at once and only updates behind.
    private static var lastPicks: [YouTubeMusicPick] = []
    @State private var state: Loading<[YouTubeMusicPick]> = lastPicks.isEmpty ? .loading : .loaded(lastPicks)

    var body: some View {
        LoadingView(state: state) { picks in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(picks.enumerated()), id: \.element.id) { index, pick in
                        PickCard(pick: pick) {
                            if let id = pick.artistID {
                                onArtist(YouTubeMusicArtist(id: id, name: pick.title))
                            } else if pick.listID != nil {
                                onList(pick)
                            } else {
                                onPlay(pick)
                            }
                        }
                        .arrives(index)
                        .sinksAtScrollEdges()
                    }
                }
            }
        }
        .task {
            let new = await Loading.from { try await YouTubeMusicQueue.shared.load { try await $0.listenAgain(token: $1) } }
            guard !Task.isCancelled else { return }
            if case .loaded(let picks) = new { Self.lastPicks = picks } else if !Self.lastPicks.isEmpty { return }
            state = new
        }
    }
}

struct PickCard: View {
    static let size: CGFloat = 132
    let pick: YouTubeMusicPick
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                QueueCover(url: pick.artworkURL, size: Self.size)
                    .clipShape(RoundedRectangle(cornerRadius: pick.artistID == nil ? 0 : Self.size / 2))
                    .overlay {
                        Image(systemName: pick.isPage ? "chevron.right" : "play.fill")
                            .font(.system(size: 24)).foregroundStyle(.white).shadow(radius: 4)
                            .scaleEffect(isHovering ? 1 : 0.4)
                            .opacity(isHovering ? 1 : 0)
                    }
                    .tilts(cornerRadius: pick.artistID == nil ? Self.size * 0.16 : Self.size / 2)
                    .padding(.bottom, 3)
                Text(pick.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                Text(pick.subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(width: Self.size, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(Motion.pop) { isHovering = hovering } }
        .help(pick.title)
    }
}

// MARK: - Search

/// Outlives the page, so leaving by accident does not lose what was typed.
@MainActor
private final class SearchMemory: ObservableObject {
    static let shared = SearchMemory()
    private static let recentsKey = "youTubeMusicRecentSearches"

    @Published var query = "" { didSet { lastUsed = .now } }
    @Published var result: (query: String, state: Loading<YouTubeMusicSearchResult>)?
    @Published private(set) var recents = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
    private var lastUsed = Date.now

    var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    func forgetIfOld() {
        if Date.now.timeIntervalSince(lastUsed) > 300 { query = "" }
    }

    /// Saved when a result is used or Return is pressed, not for every letter typed.
    func remember() {
        guard !trimmed.isEmpty else { return }
        save([trimmed] + recents.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame })
    }

    func clearRecents() { save([]) }

    private func save(_ new: [String]) {
        recents = Array(new.prefix(8))
        UserDefaults.standard.set(recents, forKey: Self.recentsKey)
    }
}

struct SearchPage: View {
    let onArtist: (YouTubeMusicArtist) -> Void
    @ObservedObject private var memory = SearchMemory.shared
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 6) {
            field
            if memory.trimmed.isEmpty {
                ScrollView(.vertical, showsIndicators: false) { recents }
            } else {
                LoadingView(state: memory.result?.query == memory.trimmed ? memory.result!.state : .loading, content: results)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(TypingWindow())
        .onAppear {
            memory.forgetIfOld()
            DispatchQueue.main.async { isFocused = true }
        }
        .task(id: memory.trimmed) {
            let query = memory.trimmed
            guard !query.isEmpty, memory.result?.query != query else { return }
            // Wait for a pause in typing
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let state = await Loading.from { try await queue.load { try await $0.search(query, token: $1) } }
            if !Task.isCancelled { memory.result = (query, state) }
        }
    }

    private var field: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(isFocused ? 1 : 0.6))
                .symbolEffect(.bounce, value: memory.trimmed)
            TextField("ค้นหาเพลงหรือศิลปิน", text: $memory.query)
                .textFieldStyle(.plain).foregroundStyle(.white)
                .focused($isFocused)
                .onSubmit { memory.remember() }
            if !memory.query.isEmpty {
                Button("ล้างคำค้นหา", systemImage: "xmark.circle.fill") { memory.query = "" }
                    .labelStyle(.iconOnly).buttonStyle(PressStyle()).foregroundStyle(.white.opacity(0.5))
                    .transition(.bloom())
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.12)))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(isFocused ? 0.35 : 0))
                .shadow(color: .white.opacity(isFocused ? 0.5 : 0), radius: 5)
        }
        .animation(Motion.glide, value: isFocused)
        .animation(Motion.pop, value: memory.query.isEmpty)
    }

    private var recents: some View {
        VStack(spacing: 2) {
            if !memory.recents.isEmpty {
                HStack {
                    Text("ค้นหาล่าสุด")
                    Spacer()
                    Button("ล้าง") { memory.clearRecents() }.buttonStyle(.plain)
                }
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).padding(.horizontal, 8)
            }
            ForEach(Array(memory.recents.enumerated()), id: \.element) { index, query in
                Button { memory.query = query } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.white.opacity(0.5))
                        Text(query).foregroundStyle(.white).lineLimit(1)
                        Spacer()
                    }
                    .font(.system(size: 12)).padding(.horizontal, 8).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .arrives(index)
            }
        }
    }

    @ViewBuilder
    private func results(_ result: YouTubeMusicSearchResult) -> some View {
        if result.artist == nil && result.songs.isEmpty {
            Text("ไม่เจอ “\(memory.trimmed)”").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    if let artist = result.artist { artistRow(artist) }
                    ForEach(Array(result.songs.enumerated()), id: \.element.id) { index, song in
                        QueueRow(song: song, isCurrent: song.videoID == queue.currentVideoID, order: index + 1, onArtist: onArtist) {
                            memory.remember()
                            Task { await queue.playKeepingQueue(song) }
                        }
                    }
                }
            }
        }
    }

    private func artistRow(_ artist: YouTubeMusicArtist) -> some View {
        Button {
            memory.remember()
            onArtist(artist)
        } label: {
            HStack(spacing: 10) {
                QueueCover(url: artist.artworkURL, size: 28).clipShape(Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(artist.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    Text("ศิลปิน").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 8).padding(.vertical, 5).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .arrives()
    }
}

/// Lets the notch take the keyboard while this view is on screen, and hands it back afterwards.
private struct TypingWindow: NSViewRepresentable {
    final class Anchor: NSView {
        private weak var typingWindow: BoringNotchSkyLightWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            typingWindow?.stopTyping()
            typingWindow = window as? BoringNotchSkyLightWindow
            typingWindow?.startTyping()
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}

// MARK: - Artist, album or playlist

struct SongsPage: View {
    let title: String
    var note: String?
    let ifEmpty: String
    let request: (YouTubeMusicHTTPClient, String) async throws -> [YouTubeMusicSong]
    let onBack: () -> Void
    var onPlayAll: (() -> Void)?
    /// Nil on the artist's own page.
    var onArtist: ((YouTubeMusicArtist) -> Void)?
    let onPlay: (YouTubeMusicSong) -> Void
    @ObservedObject private var queue = YouTubeMusicQueue.shared
    @State private var state: Loading<[YouTubeMusicSong]> = .loading

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).accessibilityLabel("ย้อนกลับ")
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let note { Text(note).font(.system(size: 11)).opacity(0.6) }
                Spacer()
                if let onPlayAll {
                    Button(action: onPlayAll) {
                        Label("เล่นทั้งหมด", systemImage: "play.fill")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().fill(.white.opacity(0.16)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .fixedSize()
                }
            }
            .foregroundStyle(.white)
            LoadingView(state: state) { songs in
                if songs.isEmpty {
                    Text(ifEmpty).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                                QueueRow(song: song, isCurrent: song.videoID == queue.currentVideoID, order: index, onArtist: onArtist) { onPlay(song) }
                            }
                        }
                    }
                }
            }
        }
        .task {
            let new = await Loading.from { try await queue.load(request) }
            if !Task.isCancelled { state = new }
        }
    }
}
