//
//  MusicManager.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 03/08/24.
//
import AppKit
import Combine
import Defaults
import SwiftUI

let defaultImage: NSImage = .init(
    systemSymbolName: "heart.fill",
    accessibilityDescription: "Album Art"
)!

class MusicManager: ObservableObject {
    // MARK: - Properties
    static let shared = MusicManager()
    private var cancellables = Set<AnyCancellable>()
    private var controllerCancellables = Set<AnyCancellable>()
    private var debounceIdleTask: Task<Void, Never>?

    // Helper to check if macOS has removed support for NowPlayingController
    public private(set) var isNowPlayingDeprecated: Bool = false
    private let mediaChecker = MediaChecker()

    // Active controller
    private var activeController: (any MediaControllerProtocol)?
    /// Kept to end its connection when it is replaced, also while another app is shown.
    private var youTubeMusic: YouTubeMusicController?

    // Published properties for UI
    @Published var songTitle: String = "I'm Handsome"
    @Published var artistName: String = "Me"
    @Published var albumArt: NSImage = defaultImage
    @Published var isPlaying = false
    @Published var album: String = "Self Love"
    @Published var isPlayerIdle: Bool = true
    @Published var animations: BoringAnimations = .init()
    @Published var avgColor: NSColor = .white
    @Published var bundleIdentifier: String? = nil
    @Published var songDuration: TimeInterval = 0
    @Published var elapsedTime: TimeInterval = 0
    @Published var timestampDate: Date = .init()
    @Published var playbackRate: Double = 1
    @Published var isShuffled: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var volume: Double = 0.5
    @Published var volumeControlSupported: Bool = true
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Published var usingAppIconForArtwork: Bool = false
    /// The captions of the video or the lyrics of the song that plays.
    @Published private(set) var timedText = TimedText()
    /// Whether the translator is waiting for a language to be downloaded.
    @Published var needsLanguage = false
    /// Bumped to have macOS ask about the download again.
    @Published var languageRequests = 0
    private var timedTextTask: Task<Void, Never>?
    private var timedTextSong: [String?] = []
    /// Kept, as the length that tells which one is right can come after them.
    private var foundLyrics: [FoundLyrics] = []
    @Published var canFavoriteTrack: Bool = false
    @Published var isFavoriteTrack: Bool = false

    /// Set from pressing play in the clock's place, or with the player closed, until the song sounds.
    @Published private(set) var songWait: SongWait?
    /// When the last wait ended with a song.
    private(set) var songWaitEnd = Date.distantPast

    private var artworkData: Data? = nil
    private var videoCoverTask: Task<Void, Never>?
    /// The cover came from YouTube, so the browser's own, which may still follow, is not needed.
    private var hasVideoCover = false

    // Store last values at the time artwork was changed
    private var lastArtworkTitle: String = "I'm Handsome"
    private var lastArtworkArtist: String = "Me"
    private var lastArtworkAlbum: String = "Self Love"
    private var lastArtworkBundleIdentifier: String? = nil

    // MARK: - Initialization
    init() {
        // Listen for changes to the default controller preference
        NotificationCenter.default.publisher(for: Notification.Name.mediaControllerChanged)
            .sink { [weak self] _ in
                self?.setActiveControllerBasedOnPreference()
            }
            .store(in: &cancellables)

        Defaults.publisher(.enableLyrics, options: [])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.loadTimedText() }
            .store(in: &cancellables)

        // Initialize deprecation check asynchronously
        Task { @MainActor in
            do {
                self.isNowPlayingDeprecated = try await self.mediaChecker.checkDeprecationStatus()
                print("Deprecation check completed: \(self.isNowPlayingDeprecated)")
            } catch {
                print("Failed to check deprecation status: \(error). Defaulting to false.")
                self.isNowPlayingDeprecated = false
            }
            
            // Initialize the active controller after deprecation check
            self.setActiveControllerBasedOnPreference()
        }
    }

    deinit {
        destroy()
    }
    
    public func destroy() {
        debounceIdleTask?.cancel()
        cancellables.removeAll()
        controllerCancellables.removeAll()

        // Release active controller
        activeController = nil
    }

    // MARK: - Setup Methods
    private func createYouTubeMusic(_ configuration: YouTubeMusicConfiguration = .default, connects: Bool = true) -> YouTubeMusicController {
        youTubeMusic?.stop()
        let controller = YouTubeMusicController(configuration: configuration, connects: connects)
        youTubeMusic = controller
        return controller
    }

    private func observe(_ controller: any MediaControllerProtocol) {
        controller.playbackStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self = self,
                      self.activeController === controller else { return }
                self.updateFromPlaybackState(state)
            }
            .store(in: &controllerCancellables)
    }

    private func createController(for type: MediaControllerType) -> (any MediaControllerProtocol)? {
        // Cleanup previous controller
        youTubeMusic?.stop()
        youTubeMusic = nil
        if activeController != nil {
            controllerCancellables.removeAll()
            activeController = nil
        }

        let newController: (any MediaControllerProtocol)?

        switch type {
        case .nowPlaying:
            // Only create NowPlayingController if not deprecated on this macOS version
            if !self.isNowPlayingDeprecated {
                newController = NowPlayingController()
            } else {
                return nil
            }
        case .appleMusic:
            newController = AppleMusicController()
        case .spotify:
            newController = SpotifyController()
        case .youtubeMusic:
            newController = createYouTubeMusic()
        }

        // Set up state observation for the new controller
        if let controller = newController { observe(controller) }

        return newController
    }

    private func setActiveControllerBasedOnPreference() {
        // The PC is always shown once picked, whatever plays on this Mac
        let device = YouTubeMusicDevice.configuration()
        if device.isRemote {
            controllerCancellables.removeAll()
            // Not before the PC has allowed this Mac, as connecting would show the question there
            let controller = createYouTubeMusic(device, connects: UserDefaults.standard.bool(forKey: device.allowedKey))
            observe(controller)
            setActiveController(controller)
            return
        }

        let preferredType = Defaults[.mediaController]
        print("Preferred Media Controller: \(preferredType)")

        // If NowPlaying is deprecated but that's the preference, use Apple Music instead
        let controllerType = (self.isNowPlayingDeprecated && preferredType == .nowPlaying)
            ? .appleMusic
            : preferredType

        if let controller = createController(for: controllerType) {
            setActiveController(controller)
            // Not before the user has approved the notch in YouTube Music, as connecting would show its prompt
            if controllerType == .nowPlaying, UserDefaults.standard.bool(forKey: device.allowedKey) {
                preferYouTubeMusic(over: controller)
            }
        } else if controllerType != .appleMusic, let fallbackController = createController(for: .appleMusic) {
            // Fallback to Apple Music if preferred controller couldn't be created
            setActiveController(fallbackController)
        }
    }

    /// macOS reports only one app, usually the latest to make a sound. This listens to YouTube Music
    /// as well, so other sounds do not replace a song that is still playing.
    private func preferYouTubeMusic(over system: any MediaControllerProtocol) {
        let youTubeMusic = createYouTubeMusic()
        // Going silent counts only after a second, so the gap between two songs does not switch apps
        let isAudible = youTubeMusic.playbackStatePublisher
            .map { $0.isPlaying && $0.volume > 0 }
            .removeDuplicates()
            .map { Just($0).delay(for: .seconds($0 ? 0 : 1), scheduler: DispatchQueue.main) }
            .switchToLatest()

        Publishers.CombineLatest3(youTubeMusic.playbackStatePublisher, isAudible, system.playbackStatePublisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] youTubeState, isAudible, systemState in
                guard let self else { return }
                let showsYouTube = youTubeState.isShown(
                    over: systemState, isAudible: isAudible, isShownNow: self.activeController === youTubeMusic)
                let controller: any MediaControllerProtocol = showsYouTube ? youTubeMusic : system
                let isSwitching = self.activeController !== controller
                if isSwitching {
                    self.activeController = controller
                    self.canFavoriteTrack = controller.supportsFavorite
                    // Both can report the same app, so waiting for the app to change would miss this
                    self.volumeControlSupported = controller.supportsVolumeControl
                }
                // While the system is shown, its own observer passes on its updates
                if showsYouTube || isSwitching {
                    self.updateFromPlaybackState(showsYouTube ? youTubeState : systemState)
                }
            }
            .store(in: &controllerCancellables)
    }

    private func setActiveController(_ controller: any MediaControllerProtocol) {
        activeController = controller
        
        self.canFavoriteTrack = controller.supportsFavorite
        self.volumeControlSupported = controller.supportsVolumeControl

        // Get current state from active controller
        forceUpdate()
    }

    // MARK: - Update Methods
    @MainActor
    private func updateFromPlaybackState(_ state: PlaybackState) {
        // Check for playback state changes (playing/paused)
        if state.isPlaying != self.isPlaying {
            NSLog("Playback state changed: \(state.isPlaying ? "Playing" : "Paused")")
            withAnimation(.smooth) {
                self.isPlaying = state.isPlaying
                self.updateIdleState(state: state.isPlaying)
            }
            if state.isPlaying { endSongWait() }

            if state.isPlaying && !state.title.isEmpty && !state.artist.isEmpty {
                self.updateSneakPeek()
            }
        }

        // Check for changes in track metadata using last artwork change values
        let titleChanged = state.title != self.lastArtworkTitle
        let artistChanged = state.artist != self.lastArtworkArtist
        let albumChanged = state.album != self.lastArtworkAlbum
        let bundleChanged = state.bundleIdentifier != self.lastArtworkBundleIdentifier

        // Check for artwork changes
        let artworkChanged = state.artwork != nil && state.artwork != self.artworkData
        let hasContentChange = titleChanged || artistChanged || albumChanged || artworkChanged || bundleChanged

        // Handle artwork and visual transitions for changed content
        if hasContentChange {
            if titleChanged || artistChanged || bundleChanged { findVideoCover(for: state) }
            if hasVideoCover {
                // Already the right one
            } else if artworkChanged, let artwork = state.artwork {
                self.updateArtwork(artwork)
            } else if state.artwork == nil {
                // Try to use app icon if no artwork but track changed
                if let appIconImage = AppIconAsNSImage(for: state.bundleIdentifier) {
                    self.usingAppIconForArtwork = true
                    self.updateAlbumArt(newAlbumArt: appIconImage)
                }
            }
            self.artworkData = state.artwork

            // Also when the next song has the same cover, or every later update would count as a change
            self.lastArtworkTitle = state.title
            self.lastArtworkArtist = state.artist
            self.lastArtworkAlbum = state.album
            self.lastArtworkBundleIdentifier = state.bundleIdentifier

            // Only update sneak peek if there's actual content and something changed
            if !state.title.isEmpty && !state.artist.isEmpty && state.isPlaying {
                self.updateSneakPeek()
            }
        }

        let durationChanged = state.duration != self.songDuration
        let playbackRateChanged = state.playbackRate != self.playbackRate
        let shuffleChanged = state.isShuffled != self.isShuffled
        let repeatModeChanged = state.repeatMode != self.repeatMode
        let volumeChanged = state.volume != self.volume
        
        if state.title != self.songTitle {
            self.songTitle = state.title
        }

        if state.artist != self.artistName {
            self.artistName = state.artist
        }

        if state.album != self.album {
            self.album = state.album
        }

        if durationChanged {
            self.songDuration = state.duration
        }

        if playbackRateChanged {
            self.playbackRate = state.playbackRate
        }
        
        if shuffleChanged {
            self.isShuffled = state.isShuffled
        }

        if state.bundleIdentifier != self.bundleIdentifier {
            self.bundleIdentifier = state.bundleIdentifier
            // Update volume control support from active controller
            self.volumeControlSupported = activeController?.supportsVolumeControl ?? false
        }

        if repeatModeChanged {
            self.repeatMode = state.repeatMode
        }
        if state.isFavorite != self.isFavoriteTrack {
            self.isFavoriteTrack = state.isFavorite
        }
        
        if volumeChanged {
            self.volume = state.volume
        }
        
        // The player reports its position every second. Views work it out themselves in between,
        // so passing on only real jumps saves redrawing the whole notch each time.
        if abs(estimatedPlaybackPosition(at: state.lastUpdated) - state.currentTime) > 0.5 {
            self.elapsedTime = state.currentTime
            self.timestampDate = state.lastUpdated
        }

        // Not for the stand-in shown before a player has said anything
        let song = state.lastUpdated == .distantPast ? [] : [state.bundleIdentifier, state.title, state.artist, state.videoID]
        if song != timedTextSong {
            timedTextSong = song
            loadTimedText()
        } else if durationChanged {
            pickLyrics()
        }
    }

    /// Looks a browser's video up on YouTube, but only once one of its tabs shows that it plays there:
    /// the names of videos on other sites must not leave this Mac. Until it is found, or if it is not there, the picture stays what the browser gave.
    @MainActor private func findVideoCover(for state: PlaybackState) {
        videoCoverTask?.cancel()
        hasVideoCover = false
        guard WindowDrop.browsers.contains(state.bundleIdentifier), !state.title.isEmpty, !state.artist.isEmpty else { return }
        videoCoverTask = Task { [weak self] in
            guard await Self.isOnYouTube(state), !Task.isCancelled,
                  let cover = try? await ImageService.shared.fetchVideoCover(title: state.title, channel: state.artist),
                  let self, !Task.isCancelled, NSImage(data: cover) != nil else { return }
            self.hasVideoCover = true
            self.updateArtwork(cover)
        }
    }

    /// False if it cannot be told, such as without the permission to read tabs.
    @MainActor private static func isOnYouTube(_ state: PlaybackState) async -> Bool {
        guard Defaults[.showAppWindows],
              let browser = NSRunningApplication.runningApplications(withBundleIdentifier: state.bundleIdentifier).first else { return false }
        // The tab can get its new name after the video has started
        for _ in 0..<3 {
            guard let windows = await XPCHelperClient.shared.windows(of: browser.processIdentifier, isBrowser: true) else { return false }
            if WindowDrop.showsYouTube(state.title, in: windows) { return true }
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return false }
        }
        return false
    }

    func toggleFavoriteTrack() {
        guard canFavoriteTrack else { return }
        // Toggle based on current state
        setFavorite(!isFavoriteTrack)
    }

    func setFavorite(_ favorite: Bool) {
        guard canFavoriteTrack else { return }
        guard let controller = activeController else { return }

        Task { @MainActor in
            await controller.setFavorite(favorite)
            try? await Task.sleep(for: .milliseconds(150))
            await controller.updatePlaybackInfo()
        }
    }

    // MARK: - Captions and lyrics
    @MainActor private func loadTimedText() {
        timedTextTask?.cancel()
        foundLyrics = []
        needsLanguage = false
        timedText = TimedText()
        guard Defaults[.enableLyrics], !timedTextSong.isEmpty, !songTitle.isEmpty else { return }
        let (title, artist, videoID) = (songTitle, artistName, timedTextSong.last ?? nil)
        let player = activeController as? YouTubeMusicController

        timedTextTask = Task { @MainActor [weak self] in
            if let player, let videoID, let captions = await player.captions(of: videoID) {
                guard !Task.isCancelled else { return }
                self?.timedText.lines = captions.lines
                guard captions.languageCode?.hasPrefix("th") != true else { return }
                let thai = await player.captions(of: videoID, inThai: true)
                guard !Task.isCancelled else { return }
                self?.timedText.thai = thai?.lines ?? []
                self?.timedText.needsThai = thai == nil
                return
            }
            let found = await FoundLyrics.search(title: title, artist: artist)
            guard !Task.isCancelled else { return }
            self?.foundLyrics = found
            self?.pickLyrics()
        }
    }

    @MainActor private func pickLyrics() {
        guard !foundLyrics.isEmpty else { return }
        let lines = FoundLyrics.lines(in: foundLyrics, lasting: songDuration)
        if lines != timedText.lines { timedText = TimedText(lines: lines, needsThai: !lines.isEmpty) }
    }

    /// Adds translated lines, unless something else plays by now. Without any, the original stays alone.
    @MainActor func addThai(_ thai: [TimedLine], to lines: [TimedLine], isLast: Bool) {
        guard timedText.lines == lines else { return }
        timedText.thai = (timedText.thai + thai).sorted { $0.start < $1.start }
        if isLast { timedText.needsThai = false }
    }

    private func updateArtwork(_ artworkData: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            if let artworkImage = NSImage(data: artworkData) {
                DispatchQueue.main.async { [weak self] in
                    self?.usingAppIconForArtwork = false
                    self?.updateAlbumArt(newAlbumArt: artworkImage)
                }
            }
        }
    }

    private func updateIdleState(state: Bool) {
        if state {
            isPlayerIdle = false
            debounceIdleTask?.cancel()
        } else {
            debounceIdleTask?.cancel()
            debounceIdleTask = Task { [weak self] in
                guard let self = self else { return }
                try? await Task.sleep(for: .seconds(Defaults[.waitInterval]))
                withAnimation {
                    self.isPlayerIdle = !self.isPlaying
                }
            }
        }
    }

    func updateAlbumArt(newAlbumArt: NSImage) {
        withAnimation(.smooth) {
            self.albumArt = newAlbumArt
            if Defaults[.coloredSpectrogram] {
                self.calculateAverageColor()
            }
        }
    }

    // MARK: - Playback Position Estimation
    public func estimatedPlaybackPosition(at date: Date = Date()) -> TimeInterval {
        guard isPlaying else { return min(elapsedTime, songDuration) }

        let timeDifference = date.timeIntervalSince(timestampDate)
        let estimated = elapsedTime + (timeDifference * playbackRate)
        return min(max(0, estimated), songDuration)
    }

    func calculateAverageColor() {
        albumArt.averageColor { [weak self] color in
            DispatchQueue.main.async {
                withAnimation(.smooth) {
                    self?.avgColor = color ?? .white
                }
            }
        }
    }

    private func updateSneakPeek() {
        if isPlaying && Defaults[.enableSneakPeek] {
            if Defaults[.sneakPeekStyles] == .standard {
                coordinator.toggleSneakPeek(status: true)
            } else {
                coordinator.toggleExpandingView(status: true, type: .music)
            }
        }
    }

    // MARK: - Public Methods for controlling playback
    func playPause() {
        Task {
            await activeController?.togglePlay()
        }
    }

    func play() {
        Task {
            await activeController?.play()
        }
    }

    func pause() {
        Task {
            await activeController?.pause()
        }
    }

    func toggleShuffle() {
        Task {
            await activeController?.toggleShuffle()
        }
    }

    func toggleRepeat() {
        Task {
            await activeController?.toggleRepeat()
        }
    }
    
    func togglePlay() {
        // Without a song there is only YouTube Music to start. Asking macOS to play would open Apple Music
        let hasSong = !songTitle.isEmpty && !(bundleIdentifier ?? "").isEmpty
        let controller = hasSong ? activeController : youTubeMusic ?? activeController
        let isClosed = controller?.isActive() == false
        let wait = !isPlaying && songWait == nil && (isPlayerIdle || isClosed)
            ? SongWait(opensPlayer: isClosed && controller is YouTubeMusicController) : nil
        if let wait { withAnimation(Motion.glide) { songWait = wait } }
        Task { @MainActor in
            await controller?.togglePlay()
            guard let wait else { return }
            // The player tells a moment later. Without a song, back to what was there
            try? await Task.sleep(for: .seconds(3))
            if songWait == wait { withAnimation(Motion.glide) { songWait = nil } }
        }
    }

    /// Plays without showing the player's window, or only opens the player if it has not allowed the notch yet.
    func startYouTubeMusic(at url: URL) {
        if youTubeMusic != nil { togglePlay() } else { NSWorkspace.shared.open(url) }
    }

    /// The moon becomes full, and the cover takes its place.
    @MainActor private func endSongWait() {
        guard let wait = songWait, wait.fullAt == nil else { return }
        let fullAt = max(.now, wait.start + Moon.shortest)
        songWait?.fullAt = fullAt
        Task {
            try? await Task.sleep(for: .seconds(fullAt.timeIntervalSinceNow + Moon.setting))
            songWaitEnd = .now
            songWait = nil
        }
    }

    func nextTrack() {
        Task {
            await activeController?.nextTrack()
        }
    }

    func previousTrack() {
        Task {
            await activeController?.previousTrack()
        }
    }

    func seek(to position: TimeInterval) {
        Task {
            await activeController?.seek(to: position)
        }
    }
    func skip(seconds: TimeInterval) {
        let newPos = min(max(0, estimatedPlaybackPosition() + seconds), songDuration)
        seek(to: newPos)
    }
    
    func setVolume(to level: Double) {
        if let controller = activeController {
            Task {
                await controller.setVolume(level)
            }
        }
    }
    func openMusicApp() {
        // The song is playing in the PC's app, not in this Mac's
        guard !YouTubeMusicDevice.configuration().isRemote else { return }
        guard let bundleID = bundleIdentifier else {
            print("Error: appBundleIdentifier is nil")
            return
        }

        let workspace = NSWorkspace.shared
        if let appURL = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            let configuration = NSWorkspace.OpenConfiguration()
            workspace.openApplication(at: appURL, configuration: configuration) { (app, error) in
                if let error = error {
                    print("Failed to launch app with bundle ID: \(bundleID), error: \(error)")
                } else {
                    print("Launched app with bundle ID: \(bundleID)")
                }
            }
        } else {
            print("Failed to find app with bundle ID: \(bundleID)")
        }
    }

    func forceUpdate() {
        // Request immediate update from the active controller
        Task { [weak self] in
            if self?.activeController?.isActive() == true {
                if let youtubeController = self?.activeController as? YouTubeMusicController {
                    await youtubeController.pollPlaybackState()
                } else {
                    await self?.activeController?.updatePlaybackInfo()
                }
            }
        }
    }
    
    
    func syncVolumeFromActiveApp() async {
        // Check if bundle identifier is valid and if the app is actually running
        guard let bundleID = bundleIdentifier, !bundleID.isEmpty,
              NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { return }
        
        var script: String?
        if bundleID == "com.apple.Music" {
            script = """
            tell application "Music"
                if it is running then
                    get sound volume
                else
                    return 50
                end if
            end tell
            """
        } else if bundleID == "com.spotify.client" {
            script = """
            tell application "Spotify"
                if it is running then
                    get sound volume
                else
                    return 50
                end if
            end tell
            """
        } else {
            // For unsupported apps, don't sync volume
            return
        }
        
        if let volumeScript = script,
           let result = try? await AppleScriptHelper.execute(volumeScript) {
            let volumeValue = result.int32Value
            let currentVolume = Double(volumeValue) / 100.0
            
            await MainActor.run {
                if abs(currentVolume - self.volume) > 0.01 {
                    self.volume = currentVolume
                }
            }
        }
    }
}
