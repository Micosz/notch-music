// Checks which app the notch shows. Run from the repo root:
// swiftc -o /tmp/priority-check checks/music-priority/main.swift boringNotch/models/PlaybackState.swift && /tmp/priority-check
import Foundation

let player = PlaybackState(bundleIdentifier: "ytm", lastUpdated: .now)
let video = PlaybackState(bundleIdentifier: "browser", isPlaying: true)
let pausedVideo = PlaybackState(bundleIdentifier: "browser")

precondition(player.isShown(over: video, isAudible: true, isShownNow: false), "a playing song wins")
precondition(!player.isShown(over: video, isAudible: false, isShownNow: true), "a silent song gives way")
precondition(player.isShown(over: pausedVideo, isAudible: false, isShownNow: true), "a paused song stays when nothing else plays")
precondition(!player.isShown(over: pausedVideo, isAudible: false, isShownNow: false), "a paused song does not come back by itself")
precondition(player.isShown(over: PlaybackState(bundleIdentifier: "ytm"), isAudible: false, isShownNow: false))
precondition(!PlaybackState(bundleIdentifier: "ytm").isShown(over: pausedVideo, isAudible: false, isShownNow: true), "a player that quit is not kept")
print("ok")
