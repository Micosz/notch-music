//
//  YouTubeMusicController.swift
//  boringNotch
//
//  Created By Alexander on 2025-03-30.
//  Modified by Pranav on 2025-06-16.
//

import Foundation
import Combine
import SwiftUI

final class YouTubeMusicController: MediaControllerProtocol {
    // MARK: - Published Properties
    @Published var playbackState = PlaybackState(
        bundleIdentifier: YouTubeMusicConfiguration.default.bundleIdentifier
    )

    private var artworkFetchTask: Task<Void, Never>?
    
    var playbackStatePublisher: AnyPublisher<PlaybackState, Never> {
        $playbackState.eraseToAnyPublisher()
    }

    var supportsVolumeControl: Bool {
        return true
    }

    var supportsFavorite: Bool { true }

    func setFavorite(_ favorite: Bool) async {
        do {
            let token = try await authManager.authenticate()
            if favorite && !playbackState.isFavorite {
                _ = try await httpClient.toggleLike(token: token)
            } else if !favorite && playbackState.isFavorite {
                _ = try await httpClient.toggleLike(token: token)
            }
            try? await Task.sleep(for: .milliseconds(150))
            await updatePlaybackInfo()
        } catch {
            print("[YouTubeMusicController] Failed to set favorite: \(error.localizedDescription)")
        }
    }

    // MARK: - Private Properties
    private let configuration: YouTubeMusicConfiguration
    private let httpClient: YouTubeMusicHTTPClient
    private let authManager: YouTubeMusicAuthManager
    private var webSocketClient: YouTubeMusicWebSocketClient?
    
    private var updateTimer: Timer?
    private var appStateObserver: Task<Void, Never>?
    private var reconnectDelay: TimeInterval = 1.0
    private var reconnectTask: Task<Void, Never>?
    /// The address of the cover shown or being loaded.
    private var artworkSource: String?
    
    /// Whether a player on another computer may be asked to let this Mac in.
    private let connects: Bool
    private var isConnecting = false
    private var isStopped = false
    private var isLaunching = false
    
    // MARK: - Initialization
    init(configuration: YouTubeMusicConfiguration = .default, connects: Bool = true) {
        self.configuration = configuration
        self.connects = connects
        self.httpClient = YouTubeMusicHTTPClient(baseURL: configuration.baseURL)
        self.authManager = YouTubeMusicAuthManager.shared(for: configuration)
        if configuration.isRemote {
            playbackState = PlaybackState(bundleIdentifier: configuration.bundleIdentifier, title: "", artist: "", album: "")
        }
        
        setupAppStateObserver()
        
        Task {
            await initializeIfAppActive()
        }
    }
    
    deinit {
        appStateObserver?.cancel()
        updateTimer?.invalidate()
    }

    /// Ends the connection for good. Without it, a controller that was replaced goes on reconnecting.
    func stop() {
        appStateObserver?.cancel()
        Task { @MainActor in
            isStopped = true
            reconnectTask?.cancel()
            stopPeriodicUpdates()
            await webSocketClient?.disconnect()
            webSocketClient = nil
        }
    }

    // MARK: - MediaControllerProtocol Implementation
    func play() async { await sendCommand(endpoint: "/play", method: "POST") }
    
    func pause() async { await sendCommand(endpoint: "/pause", method: "POST") }
    
    func togglePlay() async {
        // Pressing again while the player starts must not pause it
        guard !isLaunching else { return }
        guard isActive() || configuration.isRemote else { return await launchAndPlay() }
        await sendCommand(endpoint: "/toggle-play", method: "POST")
    }
    
    func nextTrack() async { await sendCommand(endpoint: "/next", method: "POST") }

    func previousTrack() async { await sendCommand(endpoint: "/previous", method: "POST") }
    
    func seek(to time: Double) async {
        let payload = ["seconds": time]
        await sendCommand(endpoint: "/seek-to", method: "POST", body: payload)
    }

    /// YouTube Music takes the position of its volume slider, but reports the loudness it made of it:
    /// 50 comes back as 20. This turns that back into the slider's position.
    /// shortcut: curve measured from the player, right to about 2%; measure again if the slider starts to jump
    private static func sliderLevel(for loudness: Double) -> Double {
        log(1 + 15 * loudness / 100) / log(16)
    }

    func setVolume(_ level: Double) async {
        let clampedLevel = max(0.0, min(1.0, level))
        let volumePercentage = Int(clampedLevel * 100)
        let payload = ["volume": volumePercentage]
        await sendCommand(endpoint: "/volume", method: "POST", body: payload)
    }
    func fetchShuffleState() async { await sendCommand(endpoint: "/shuffle", method: "GET", refresh: false) }
    func fetchRepeatMode() async { await sendCommand(endpoint: "/repeat-mode", method: "GET", refresh: false) }
    
    func toggleShuffle() async { await sendCommand(endpoint: "/shuffle", method: "POST") }
    func toggleRepeat() async { await sendCommand(endpoint: "/switch-repeat", method: "POST") }

    nonisolated func isActive() -> Bool {
        // Another computer's apps cannot be seen; only connecting shows whether its player is there
        configuration.isRemote ? connects : NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == configuration.bundleIdentifier
        }
    }
    
    /// Nil when there are none, also when the player is too old to give them.
    func captions(of videoID: String, inThai: Bool = false) async -> CaptionsResponse? {
        for _ in 0..<5 {
            guard let token = try? await authManager.authenticate(),
                  let found = try? await httpClient.getCaptions(inThai: inThai, token: token) else { return nil }
            if found.videoId == videoID { return found.lines.isEmpty ? nil : found }
            // The player says which video is next a moment before it has it
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    @MainActor func updatePlaybackInfo() async {
        guard isActive() else {
            resetPlaybackState()
            return
        }
        
        do {
            let token = try await authManager.authenticate()
            let response = try await httpClient.getPlaybackInfo(token: token)
            await updatePlaybackState(with: response)
            // The song info has no volume, and the player only announces changes to it
            if let volume = try? await httpClient.getVolumeState(token: token) {
                let level = volume.isMuted ? 0 : Self.sliderLevel(for: volume.state)
                if level != playbackState.volume { playbackState.volume = level }
            }
            // Fetch like state if supported
            do {
                let likeResp = try await httpClient.getLikeState(token: token)
                var newState = playbackState
                    if let state = likeResp.state {
                        switch state.uppercased() {
                        case "LIKE":
                            newState.isFavorite = true
                        case "DISLIKE":
                            // We don't have a separate dislike UI yet, treat as not favorited
                            newState.isFavorite = false
                        default:
                            newState.isFavorite = false
                        }
                    } else {
                        newState.isFavorite = false
                    }
                playbackState = newState
            } catch {
                // Don't treat it as an error if the like endpoint doesn't exist — just skip
            }
        } catch YouTubeMusicError.authenticationRequired {
            await authManager.invalidateToken()
        } catch {
            print("[YouTubeMusicController] Failed to update playback info: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Private Methods
    private func setupAppStateObserver() {
        appStateObserver = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    let launchNotifications = NSWorkspace.shared.notificationCenter.notifications(
                        named: NSWorkspace.didLaunchApplicationNotification
                    )
                    
                    for await notification in launchNotifications {
                        await self?.handleAppLaunched(notification)
                    }
                }
                
                group.addTask {
                    for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                        await self?.reconnectNow()
                    }
                }

                group.addTask {
                    for await _ in NotificationCenter.default.notifications(named: .youTubeMusicCameBack) {
                        await self?.reconnectNow()
                    }
                }

                group.addTask {
                    let terminateNotifications = NSWorkspace.shared.notificationCenter.notifications(
                        named: NSWorkspace.didTerminateApplicationNotification
                    )
                    
                    for await notification in terminateNotifications {
                        await self?.handleAppTerminated(notification)
                    }
                }
            }
        }
    }
    
    @MainActor private func reconnectNow() async {
        guard !isConnecting else { return }
        reconnectTask?.cancel()
        reconnectDelay = configuration.reconnectDelay.lowerBound
        await initializeIfAppActive()
    }

    @MainActor private func handleAppLaunched(_ notification: Notification) async {
        guard !configuration.isRemote, let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == configuration.bundleIdentifier else {
            return
        }
        
        await initializeIfAppActive()
    }
    
    @MainActor private func handleAppTerminated(_ notification: Notification) async {
        guard !configuration.isRemote, let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == configuration.bundleIdentifier else {
            return
        }
        
        Task { @MainActor in
            // Keep observing launches, so reopening the player connects again
            stopPeriodicUpdates()
        }
        
        Task {
            await webSocketClient?.disconnect()
            webSocketClient = nil
        }
        
        resetPlaybackState()
    }
    
    @MainActor private func initializeIfAppActive() async {
        guard isActive(), !isStopped, !isConnecting, webSocketClient == nil else { return }
        isConnecting = true
        
        do {
            // A saved token says nothing about whether the player is there
            try await httpClient.ping()
            let token = try await authManager.authenticate()
            guard !isStopped else { return }
            await setupWebSocketIfPossible(token: token)
            isConnecting = false
            startPeriodicUpdates()
            // The player's first message may hold modes it has not read yet
            await pollPlaybackState()
        } catch {
            isConnecting = false
            print("[YouTubeMusicController] Failed to initialize: \(error.localizedDescription)")
            if configuration.isRemote && playbackState.isPlaying { playbackState.isPlaying = false }
            // Trying again after a refusal would show the question again. The notch has a button for it.
            if case YouTubeMusicError.authenticationRequired = error { return }
            scheduleReconnect()
        }
    }
    
    @MainActor private func setupWebSocketIfPossible(token: String) async {
        guard let wsURL = WebSocketURLBuilder.buildURL(from: configuration.baseURL, token: token) else {
            print("[YouTubeMusicController] Failed to build WebSocket URL")
            return
        }
        
        let client = YouTubeMusicWebSocketClient(
            onMessage: { [weak self] data in
                await self?.handleWebSocketMessage(data)
            },
            onDisconnect: { [weak self] in
                await self?.handleWebSocketDisconnect()
            }
        )
        
        // Before connecting, which can fail and clear it right away
        webSocketClient = client
        stopPeriodicUpdates() // WebSocket will provide real-time updates
        reconnectDelay = configuration.reconnectDelay.lowerBound
        await client.connect(to: wsURL)
    }
    
    @MainActor private func handleWebSocketMessage(_ data: Data) async {
        guard let message = WebSocketMessage(from: data) else {
            if let response = try? JSONDecoder().decode(PlaybackResponse.self, from: data) {
                await updatePlaybackState(with: response)
            }
            return
        }
        switch message.type {
        case .playerInfo, .videoChanged, .playerStateChanged:
            if let data = message.extractData(),
               let response = PlaybackResponse.from(websocketData: data) {
                await updatePlaybackState(with: response)
            }
            // The message does not say whether the new song is a favorite
            if message.type == .videoChanged { Task { await updatePlaybackInfo() } }

        case .positionChanged:
            guard let data = message.extractData() else { return }

            var position: Double? = nil
            if let pos = data["position"] as? Double {
                position = pos
            } else if let elapsed = data["elapsedSeconds"] as? Double {
                position = elapsed
            }
            guard let newPosition = position else { return }

            var copied = playbackState
            copied.currentTime = newPosition
            copied.lastUpdated = Date()
            if copied != playbackState { playbackState = copied }

        case .repeatChanged:
            guard let data = message.extractData() else { return }
            var copy = playbackState

            if let repeatStr = data["repeat"] as? String {
                switch repeatStr.uppercased() {
                case "NONE": copy.repeatMode = .off
                case "ALL": copy.repeatMode = .all
                case "ONE": copy.repeatMode = .one
                default: break
                }
            }
            copy.lastUpdated = Date()
            if copy != playbackState { playbackState = copy }

        case .shuffleChanged:
            guard let data = message.extractData() else { return }
            var copy = playbackState
            if let shuffle = data["shuffle"] as? Bool { copy.isShuffled = shuffle }
            else if let shuffle = data["isShuffled"] as? Bool { copy.isShuffled = shuffle }
            copy.lastUpdated = Date()
            if copy != playbackState { playbackState = copy }

        case .volumeChanged:
            guard let data = message.extractData() else { return }
            var copy = playbackState
            if data["muted"] as? Bool == true {
                copy.volume = 0
            } else if let volume = data["volume"] as? Double {
                copy.volume = Self.sliderLevel(for: volume)
            } else if let volume = data["volume"] as? Int {
                copy.volume = Self.sliderLevel(for: Double(volume))
            }
            copy.lastUpdated = Date()
            if copy != playbackState { playbackState = copy }
        }
    }
    
    @MainActor private func handleWebSocketDisconnect() async {
        webSocketClient = nil
        guard !isStopped else { return }
        startPeriodicUpdates() // Fallback to polling
        scheduleReconnect()
    }
    
    @MainActor private func scheduleReconnect() {
        guard !isStopped else { return }
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, configuration.reconnectDelay.upperBound)

        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.initializeIfAppActive()
        }
    }
    
    @MainActor private func startPeriodicUpdates() {
        guard isActive() && webSocketClient == nil else { return }
        
        stopPeriodicUpdates()
        
        updateTimer = Timer.scheduledTimer(withTimeInterval: configuration.updateInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.updatePlaybackInfo()
            }
        }
    }
    
    @MainActor private func stopPeriodicUpdates() {
        updateTimer?.invalidate()
        updateTimer = nil
    }

    @MainActor func pollPlaybackState() async {
        if !isActive() {
            return
        }
        
        await fetchRepeatMode()
        await fetchShuffleState()
        await updatePlaybackInfo()
    }
    
    @MainActor private func sendCommand(
        endpoint: String,
        method: String = "POST",
        body: (any Codable & Sendable)? = nil,
        refresh: Bool = true
    ) async {
        do {
            let token = try await authManager.authenticate()
            
            let data = try await httpClient.sendCommand(
                endpoint: endpoint,
                method: method,
                body: body,
                token: token
            )
            // Lightweight endpoint-specific parsing
            if endpoint == "/shuffle" {
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let shuffleState = json["state"] as? Bool {
                    playbackState.isShuffled = shuffleState
                } else {
                    playbackState.isShuffled = !playbackState.isShuffled
                }
            } else if endpoint == "/repeat-mode" {
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let mode = json["mode"] as? String { updateRepeatMode(mode) }
                }
            }  else if endpoint == "/switch-repeat" {
                // Find next repeat mode
                let nextMode: RepeatMode
                switch playbackState.repeatMode {
                case .off: nextMode = .all
                case .all: nextMode = .one
                case .one: nextMode = .off
                }
                playbackState.repeatMode = nextMode
            } else if refresh && webSocketClient == nil {
                try? await Task.sleep(for: .milliseconds(100))
                await updatePlaybackInfo()
            }
        } catch YouTubeMusicError.authenticationRequired {
            await authManager.invalidateToken()
        } catch {
            print("[YouTubeMusicController] Command failed: \(error.localizedDescription)")
        }
    }
    
    @MainActor private func updatePlaybackState(with response: PlaybackResponse) async {
        var newState = playbackState
        
        newState.isPlaying = !response.isPaused

        if let title = response.title {
            newState.title = title
        }

        if let artist = response.artist {
            newState.artist = artist
        }

        if let videoID = response.videoId {
            newState.videoID = videoID
        }

        if let album = response.album {
            newState.album = album
        }

        if let elapsed = response.elapsedSeconds {
            newState.currentTime = elapsed
        }

        if let duration = response.songDuration {
            newState.duration = duration
        }

        newState.lastUpdated = Date()
        
        if let shuffled = response.isShuffled {
            newState.isShuffled = shuffled
        }
        
        if let mode = response.repeatMode {
            switch mode {
            case 0: newState.repeatMode = .off
            case 1: newState.repeatMode = .all
            case 2: newState.repeatMode = .one
            default: break
            }
        }

        if let volume = response.volume {
            newState.volume = Self.sliderLevel(for: volume)
        }

        if newState != playbackState {
            playbackState = newState
        }

        // Most messages have no image, so they must not stop one that is still loading
        if let source = response.imageSrc, source != artworkSource, let url = URL(string: source) {
            artworkSource = source
            artworkFetchTask?.cancel()
            artworkFetchTask = Task { @MainActor [weak self] in
                let data = try? await ImageService.shared.fetchImageData(from: url)
                guard let self, !Task.isCancelled else { return }
                if let data { self.playbackState.artwork = data } else { self.artworkSource = nil }
            }
        }
    }
    
    @MainActor private func resetPlaybackState() {
        artworkFetchTask?.cancel()
        artworkSource = nil
        playbackState = PlaybackState(
            bundleIdentifier: configuration.bundleIdentifier,
            isPlaying: false
        )
    }
    
    /// Opens the player behind everything else, without its window, and plays the song it stopped at.
    @MainActor private func launchAndPlay() async {
        guard !isLaunching,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: configuration.bundleIdentifier)
        else { return }
        isLaunching = true
        defer { isLaunching = false }

        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        guard (try? await NSWorkspace.shared.openApplication(at: url, configuration: options)) != nil else { return }

        // The player answers before its page can play, so ask until the song does
        for _ in 0..<30 {
            try? await Task.sleep(for: .seconds(1))
            guard isActive(), !isStopped else { return }
            guard let token = try? await authManager.authenticate(),
                  let song = try? await httpClient.getPlaybackInfo(token: token) else { continue }
            if !song.isPaused { return }
            _ = try? await httpClient.sendCommand(endpoint: "/play", token: token)
        }
        // Nothing to play, so show the player to pick something
        NSWorkspace.shared.open(url)
    }

     @MainActor private func updateRepeatMode(_ mode: String) {
        var target: RepeatMode? = nil
        switch mode {
            case "NONE": target = .off
            case "ALL": target = .all
            case "ONE": target = .one
            default: break
        }
        if let target, target != playbackState.repeatMode { playbackState.repeatMode = target }
    }
    
}
