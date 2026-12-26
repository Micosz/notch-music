//
//  YouTubeMusicModels.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-14.
//

import Foundation

// MARK: - Configuration
struct YouTubeMusicConfiguration: Equatable, Sendable {
    let baseURL: String
    let bundleIdentifier: String
    let reconnectDelay: ClosedRange<TimeInterval>
    let updateInterval: TimeInterval
    
    static let `default` = YouTubeMusicConfiguration(
        baseURL: "http://localhost:26538",
        bundleIdentifier: "com.github.th-ch.youtube-music",
        reconnectDelay: 1...60,
        updateInterval: 2.0
    )

    /// Whether the player is on another computer.
    var isRemote: Bool { baseURL != Self.default.baseURL }

    /// Set after the first success, so opening the notch never shows YouTube Music's approval prompt by surprise.
    /// Not "youTubeMusicQueueConnected", which older versions set for a name that is no longer allowed.
    var allowedKey: String { isRemote ? "youTubeMusicAllowed \(baseURL)" : "youTubeMusicAllowed" }
}

// MARK: - Where the music plays
/// This Mac, or a PC on the home network. The media controller and the queue both follow it.
enum YouTubeMusicDevice {
    static let addressKey = "youTubeMusicPCAddress"
    static let playsOnPCKey = "youTubeMusicPlaysOnPC"

    static func configuration(from defaults: UserDefaults = .standard) -> YouTubeMusicConfiguration {
        let mac = YouTubeMusicConfiguration.default
        guard defaults.bool(forKey: playsOnPCKey), let address = defaults.string(forKey: addressKey) else { return mac }
        return YouTubeMusicConfiguration(
            baseURL: "http://\(address):26538",
            bundleIdentifier: mac.bundleIdentifier,
            reconnectDelay: mac.reconnectDelay,
            updateInterval: mac.updateInterval
        )
    }

    /// The name or IP address in what was typed, which may be a whole web address.
    static func address(from typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard let host = URLComponents(string: text.contains("://") ? text : "http://" + text)?.host, !host.isEmpty,
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
        else { return nil }
        return host
    }
}

// MARK: - Client name
/// The name this Mac connects to YouTube Music with, also shown when it asks whether to allow it.
/// An allowed name gets in without a question, so it must be impossible to guess.
enum YouTubeMusicClientID {
    static let current = load(from: .standard, computer: Host.current().localizedName ?? "")

    static func load(from defaults: UserDefaults, computer: String) -> String {
        let key = "youTubeMusicClientID"
        if let saved = defaults.string(forKey: key) { return saved }
        let name = computer.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let id = "boringNotch-\(name)-\(UUID().uuidString)"
        defaults.set(id, forKey: key)
        return id
    }
}

// MARK: - API Models
struct AuthResponse: Decodable, Sendable {
    let accessToken: String
}

struct PlaybackResponse: Decodable, Sendable {
    let isPaused: Bool
    let videoId: String?
    let title: String?
    let artist: String?
    let album: String?
    let elapsedSeconds: Double?
    let songDuration: Double?
    let imageSrc: String?
    let repeatMode: Int?
    let isShuffled: Bool?
    let volume: Double?
}

struct CaptionsResponse: Decodable, Sendable {
    let videoId: String
    let languageCode: String?
    let lines: [TimedLine]
}

// MARK: - Queue
struct YouTubeMusicSong: Identifiable, Equatable, Sendable {
    /// Position in its list. For the queue this is the player's own index, which `PATCH /queue` expects.
    let id: Int
    let videoID: String?
    /// The list the song was shown in, so playing it continues with that list.
    var playlistID: String?
    let title: String
    var artist: String
    var artistID: String?
    let length: String
    /// Only in search results and artist pages, already worded by YouTube Music.
    var plays: String?
    var artworkURL: URL?
    var isCurrent = false

    /// The artist of the song that plays in Home, if the queue knows their page.
    static func artist(of title: String, by artist: String, in queue: [YouTubeMusicSong]) -> YouTubeMusicArtist? {
        guard let current = queue.first(where: \.isCurrent), let id = current.artistID,
              current.title == title || current.artist == artist else { return nil }
        return YouTubeMusicArtist(id: id, name: artist.isEmpty ? current.artist : artist)
    }
}

struct QueueResponse: Decodable, Sendable {
    private struct Runs: Decodable {
        struct Run: Decodable {
            struct Endpoint: Decodable {
                struct Browse: Decodable { let browseId: String? }
                let browseEndpoint: Browse?
            }
            let text: String
            let navigationEndpoint: Endpoint?
        }
        let runs: [Run]?
        var text: String { (runs ?? []).map(\.text).joined() }
        var artistID: String? { runs?.lazy.compactMap { $0.navigationEndpoint?.browseEndpoint?.browseId }.first { $0.hasPrefix("UC") } }
    }

    private struct Renderer: Decodable {
        struct Thumbnails: Decodable {
            struct Thumbnail: Decodable {
                let url: String
                let width: Int?
            }
            let thumbnails: [Thumbnail]?
        }
        let videoId: String?
        let title: Runs?
        let shortBylineText: Runs?
        let longBylineText: Runs?
        let lengthText: Runs?
        let thumbnail: Thumbnails?
        let selected: Bool?
    }

    private struct Item: Decodable {
        struct Video: Decodable { let playlistPanelVideoRenderer: Renderer? }
        struct Wrapper: Decodable { let primaryRenderer: Video? }
        let playlistPanelVideoRenderer: Renderer?
        let playlistPanelVideoWrapperRenderer: Wrapper?
    }

    private enum CodingKeys: String, CodingKey { case items }

    let songs: [YouTubeMusicSong]

    init(from decoder: Decoder) throws {
        let items = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent([Item].self, forKey: .items) ?? []
        // Number the items before dropping unreadable ones, so indexes still match the player's queue
        songs = items.enumerated().compactMap { index, item in
            guard let song = item.playlistPanelVideoRenderer
                ?? item.playlistPanelVideoWrapperRenderer?.primaryRenderer?.playlistPanelVideoRenderer
            else { return nil }
            let covers = song.thumbnail?.thumbnails ?? []
            let cover = covers.first { ($0.width ?? 0) >= 140 } ?? covers.last
            return YouTubeMusicSong(
                id: index,
                videoID: song.videoId,
                title: song.title?.text ?? "",
                artist: song.shortBylineText?.text ?? "",
                artistID: song.longBylineText?.artistID,
                length: song.lengthText?.text ?? "",
                artworkURL: cover.flatMap { URL(string: $0.url) },
                isCurrent: song.selected ?? false
            )
        }
    }
}

// MARK: - WebSocket Message Types
enum WebSocketMessageType: String, Sendable {
    case playerInfo = "PLAYER_INFO"
    case videoChanged = "VIDEO_CHANGED"
    case playerStateChanged = "PLAYER_STATE_CHANGED"
    case positionChanged = "POSITION_CHANGED"
    case volumeChanged = "VOLUME_CHANGED"
    case repeatChanged = "REPEAT_CHANGED"
    case shuffleChanged = "SHUFFLE_CHANGED"
}

struct WebSocketMessage {
    let type: WebSocketMessageType
    private let parsedJSON: [String: Any]?

    init?(from data: Data) {
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        guard let typeString = json?["type"] as? String,
              let messageType = WebSocketMessageType(rawValue: typeString) else {
            return nil
        }

        self.type = messageType
        self.parsedJSON = json
    }

    func extractData() -> [String: Any]? {
        parsedJSON
    }
}

// MARK: - Extensions
extension PlaybackResponse {
    static func from(websocketData: [String: Any]) -> PlaybackResponse? {
        let songData = websocketData["song"] as? [String: Any]
        
        let isPaused: Bool
        if let paused = songData?["isPaused"] as? Bool {
            isPaused = paused
        } else if let playing = websocketData["isPlaying"] as? Bool {
            isPaused = !playing
        } else {
            isPaused = true
        }
        
        let title = (songData?["title"] as? String) ??
                   (songData?["alternativeTitle"] as? String) ??
                   (websocketData["title"] as? String)
        let artist = (songData?["artist"] as? String) ?? (websocketData["artist"] as? String)
        let album = songData?["album"] as? String

        let elapsed = extractDouble(from: songData, key: "elapsedSeconds") ??
                     extractDouble(from: websocketData, key: "position")

        let duration = extractDouble(from: songData, key: "songDuration") ??
                      extractDouble(from: websocketData, key: "songDuration")
        
        let imageSrc = (songData?["imageSrc"] as? String) ?? (websocketData["imageSrc"] as? String)
        let isShuffled = (websocketData["shuffle"] as? Bool) ?? (songData?["isShuffled"] as? Bool)

        var repeatModeInt: Int? = nil
        if let repeatVal = websocketData["repeat"] as? String {
            switch repeatVal.uppercased() {
            case "NONE": repeatModeInt = 0
            case "ALL": repeatModeInt = 1
            case "ONE": repeatModeInt = 2
            default: break
            }
        } else if let repeatStr = songData?["repeat"] as? String {
            switch repeatStr.uppercased() {
            case "NONE": repeatModeInt = 0
            case "ALL": repeatModeInt = 1
            case "ONE": repeatModeInt = 2
            default: break
            }
        }
        
        let isMuted = websocketData["muted"] as? Bool ?? false
        let volume = isMuted ? 0 : extractDouble(from: websocketData, key: "volume") ?? extractDouble(from: songData, key: "volume")

        return PlaybackResponse(
            isPaused: isPaused,
            videoId: songData?["videoId"] as? String,
            title: title,
            artist: artist,
            album: album,
            elapsedSeconds: elapsed,
            songDuration: duration,
            imageSrc: imageSrc,
            repeatMode: repeatModeInt,
            isShuffled: isShuffled,
            volume: volume
        )
    }
    
}

private func extractDouble(from dict: [String: Any]?, key: String) -> Double? {
    guard let dict = dict else { return nil }
    if let value = dict[key] as? Double {
        return value
    } else if let value = dict[key] as? Int {
        return Double(value)
    }
    return nil
}
