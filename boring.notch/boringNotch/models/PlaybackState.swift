//
//  PlaybackState.swift
//  boringNotch
//
//  Created by Alexander on 2025-03-29.
//

import Foundation

enum RepeatMode: Int, Codable {
    case off = 1
    case one = 2
    case all = 3
}

struct PlaybackState {
    var bundleIdentifier: String
    var isPlaying: Bool = false
    var title: String = "I'm Handsome"
    var artist: String = "Me"
    var album: String = "Self Love"
    /// Only from YouTube Music.
    var videoID: String?
    var currentTime: Double = 0
    var duration: Double = 0
    var playbackRate: Double = 1
    var isShuffled: Bool = false
    var repeatMode: RepeatMode = .off
    var lastUpdated: Date = Date.distantPast
    var artwork: Data?
    var volume: Double = 0.5
    var isFavorite: Bool = false
}

extension PlaybackState: Equatable {
    static func == (lhs: PlaybackState, rhs: PlaybackState) -> Bool {
        return lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.isPlaying == rhs.isPlaying
            && lhs.title == rhs.title
            && lhs.artist == rhs.artist
            && lhs.album == rhs.album
            && lhs.videoID == rhs.videoID
            && lhs.currentTime == rhs.currentTime
            && lhs.duration == rhs.duration
            && lhs.isShuffled == rhs.isShuffled
            && lhs.repeatMode == rhs.repeatMode
            && lhs.artwork == rhs.artwork
            && lhs.isFavorite == rhs.isFavorite
            && lhs.volume == rhs.volume
    }
}

extension PlaybackState {
    /// Whether YouTube Music (self) is shown instead of what macOS reports as now playing.
    /// It wins whenever it can be heard. Once silent it gives way only to another app that is playing.
    func isShown(over system: PlaybackState, isAudible: Bool, isShownNow: Bool) -> Bool {
        if isAudible { return true }
        // Nothing heard from the player yet, or it has quit
        guard lastUpdated != .distantPast else { return false }
        return system.bundleIdentifier == bundleIdentifier || (isShownNow && !system.isPlaying)
    }
}
