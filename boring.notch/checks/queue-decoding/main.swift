// Checks reading the YouTube Music queue and pages, the name this Mac connects with, and where the music plays. Run from the repo root:
// swiftc -o /tmp/queue-check checks/queue-decoding/main.swift "boringNotch/MediaControllers/YouTube Music Controller/"YouTubeMusic{Models,Pages,Networking}.swift boringNotch/models/TimedText.swift && /tmp/queue-check
import Foundation

func songs(_ json: String) throws -> [YouTubeMusicSong] {
    try JSONDecoder().decode(QueueResponse.self, from: Data(json.utf8)).songs
}

let plain = #"{"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"One"}]},"shortBylineText":{"runs":[{"text":"A"},{"text":" & "},{"text":"B"}]},"lengthText":{"runs":[{"text":"3:42"}]},"thumbnail":{"thumbnails":[{"url":"https://x/60","width":60},{"url":"https://x/226","width":226}]},"selected":false}}"#
let wrapped = #"{"playlistPanelVideoWrapperRenderer":{"primaryRenderer":{"playlistPanelVideoRenderer":{"title":{"runs":[{"text":"Two"}]},"selected":true}}}}"#
let result = try songs(#"{"items":[\#(plain),{"somethingElse":{}},\#(wrapped)]}"#)

precondition(result.map(\.title) == ["One", "Two"])
precondition(result.map(\.id) == [0, 2], "indexes must match the player's queue, unreadable items included")
precondition(result[0].artist == "A & B" && result[0].length == "3:42")
precondition(result[0].artworkURL?.absoluteString == "https://x/226")
precondition(result.map(\.isCurrent) == [false, true])
let empty = try songs("{}")
precondition(empty.isEmpty)

// Search rows pack "artist • album • length" in one column; artist pages keep the length separate
func column(_ runs: String) -> String { #"{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[\#(runs)]}}}"# }
let artistRun = #"{"text":"A","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}"#
let found = #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v1"},"flexColumns":[\#(column(#"{"text":"One"}"#)),\#(column(artistRun + #",{"text":" • "},{"text":"Album"},{"text":" • "},{"text":"1:03:27"}"#)),\#(column(#"{"text":"34M"}"#))]}}"#
let listed = #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v2"},"flexColumns":[\#(column(#"{"text":"Two","navigationEndpoint":{"watchEndpoint":{"videoId":"v2","playlistId":"P"}}}"#)),\#(column(artistRun))],"fixedColumns":[{"x":{"text":{"runs":[{"text":"4:02"}]}}}]}}"#
let rows = try YouTubeMusicPage(Data(#"{"a":{"b":[\#(found),{"musicResponsiveListItemRenderer":{}},\#(listed)]}}"#.utf8)).songs
precondition(rows.map(\.title) == ["One", "Two"] && rows.map(\.videoID) == ["v1", "v2"])
precondition(rows.map(\.length) == ["1:03:27", "4:02"] && rows.map(\.artist) == ["A", "A"] && rows.map(\.artistID) == ["UC1", "UC1"])
precondition(rows[0].plays == "34M" && rows[1].playlistID == "P")

// "Listen again" cards: a mix only plays, a playlist and an album open their songs
func card(_ title: String, _ browseID: String, _ playlistID: String) -> String {
    #"{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"\#(title)"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"\#(browseID)"}},"thumbnailOverlay":{"playNavigationEndpoint":{"watchPlaylistEndpoint":{"playlistId":"\#(playlistID)"}}}}}"#
}
let picks = try YouTubeMusicPage(Data(#"{"musicCarouselShelfRenderer":{"contents":[\#(card("Mix", "FEmix", "RD")),\#(card("Mine", "VLPL1", "PL1")),\#(card("Album", "MPRE1", "OL"))]}}"#.utf8)).listenAgain
precondition(picks.map(\.listID) == [nil, "VLPL1", "MPRE1"] && picks.map(\.isPage) == [false, true, true])
precondition(picks.map(\.playlistID) == ["RD", "PL1", "OL"])

let albumRow = #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"v3"},"flexColumns":[\#(column(#"{"text":"Intro"}"#)),{"x":{"text":{}}}],"fixedColumns":[{"x":{"text":{"runs":[{"text":"1:03"}]}}}]}}"#
let album = try YouTubeMusicPage(Data(#"{"header":{"musicResponsiveHeaderRenderer":{"straplineTextOne":{"runs":[\#(artistRun)]}}},"tracks":{"musicShelfRenderer":{"contents":[\#(albumRow)]}}}"#.utf8)).songs(of: picks[2])
precondition(album.map(\.title) == ["Intro"] && album[0].artist == "A" && album[0].artistID == "UC1", "an album's songs get its artist")
precondition(album[0].playlistID == "OL" && album[0].length == "1:03", "and go on with the album")
let playlist = try YouTubeMusicPage(Data(#"{"a":{"musicPlaylistShelfRenderer":{"contents":[\#(listed)]}},"b":{"musicShelfRenderer":{"contents":[\#(found)]}}}"#.utf8)).songs(of: picks[1])
precondition(playlist.map(\.title) == ["Two"] && playlist[0].artist == "A" && playlist[0].playlistID == "P", "only the playlist's own songs")

func playing(_ artistID: String?, isCurrent: Bool = true) -> [YouTubeMusicSong] {
    [YouTubeMusicSong(id: 0, videoID: "v1", title: "Song", artist: "Band", artistID: artistID, length: "3:00", artworkURL: nil, isCurrent: isCurrent)]
}
precondition(YouTubeMusicSong.artist(of: "Song", by: "Other", in: playing("UC1")) == YouTubeMusicArtist(id: "UC1", name: "Other"), "the title is enough")
precondition(YouTubeMusicSong.artist(of: "Different", by: "Band", in: playing("UC1")) == YouTubeMusicArtist(id: "UC1", name: "Band"), "so is the artist")
precondition(YouTubeMusicSong.artist(of: "Song", by: "", in: playing("UC1"))?.name == "Band", "a missing name comes from the queue")
precondition(YouTubeMusicSong.artist(of: "Other", by: "Someone", in: playing("UC1")) == nil, "another song has another artist")
precondition(YouTubeMusicSong.artist(of: "Song", by: "Band", in: playing(nil)) == nil, "an artist without a page cannot be opened")
precondition(YouTubeMusicSong.artist(of: "Song", by: "Band", in: playing("UC1", isCurrent: false)) == nil, "nothing plays")

let suite = "queue-decoding-check"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
let clientID = YouTubeMusicClientID.load(from: defaults, computer: "Mark’s Mac บ้าน/1")
precondition(clientID.wholeMatch(of: #/boringNotch-MarksMac1-[0-9A-F-]{36}/#) != nil, "the name says which computer it is and is safe in an address")
precondition(YouTubeMusicClientID.load(from: defaults, computer: "Renamed") == clientID, "the name is kept")
defaults.removePersistentDomain(forName: suite)
precondition(YouTubeMusicClientID.load(from: defaults, computer: "Mark’s Mac 1") != clientID, "every computer gets its own name")
defaults.removePersistentDomain(forName: suite)

precondition(["192.168.1.20", " MicIn.local ", "http://192.168.1.20:26538/", "MicIn:26538"].map(YouTubeMusicDevice.address(from:))
    == ["192.168.1.20", "MicIn.local", "192.168.1.20", "MicIn"], "an address is read however it was typed")
precondition(["", "my pc", "http://"].allSatisfy { YouTubeMusicDevice.address(from: $0) == nil }, "anything else is refused")

let mac = YouTubeMusicDevice.configuration(from: defaults)
precondition(!mac.isRemote && mac.baseURL == "http://localhost:26538", "without a PC everything stays on this Mac")
defaults.set(true, forKey: YouTubeMusicDevice.playsOnPCKey)
precondition(!YouTubeMusicDevice.configuration(from: defaults).isRemote, "the PC cannot be picked without its address")
defaults.set("MicIn.local", forKey: YouTubeMusicDevice.addressKey)
let pc = YouTubeMusicDevice.configuration(from: defaults)
precondition(pc.isRemote && pc.baseURL == "http://MicIn.local:26538", "the choice is remembered")
precondition(pc.allowedKey != mac.allowedKey, "each computer is allowed separately")
defaults.removePersistentDomain(forName: suite)

precondition(YouTubeMusicFailure(YouTubeMusicError.authenticationRequired) == .notAllowed)
precondition(YouTubeMusicFailure(YouTubeMusicError.awaitingApproval) == .waiting)
precondition(YouTubeMusicFailure(URLError(.timedOut)) == .unreachable && YouTubeMusicFailure(URLError(.cannotFindHost)) == .unreachable)
precondition(YouTubeMusicFailure.unreachable.message(onPC: true).title == "ต่อคอมไม่ได้")
precondition(YouTubeMusicFailure.notAllowed.message(onPC: true).title != "ต่อคอมไม่ได้", "a refusal is not called a lost connection")
precondition(YouTubeMusicFailure.waiting.keepsTrying(onPC: true) && YouTubeMusicFailure.unreachable.keepsTrying(onPC: true))
precondition(!YouTubeMusicFailure.notAllowed.keepsTrying(onPC: true), "a refusal is not followed by another question")
precondition(!YouTubeMusicFailure.unreachable.keepsTrying(onPC: false))

func video(_ title: String, by channel: String, cover: String) -> String {
    #"{"videoRenderer":{"title":{"runs":[{"text":"\#(title)"}]},"ownerText":{"runs":[{"text":"\#(channel)"}]},"thumbnail":{"thumbnails":[{"url":"\#(cover)","width":360}]}}}"#
}
let videos = try YouTubeMusicPage(Data(#"{"a":[\#(video("Clip", by: "Copycat", cover: "https://x/1")),\#(video("Clip ", by: "Maker", cover: "https://x/2"))]}"#.utf8))
precondition(videos.videoCover(title: "Clip", channel: "Maker")?.absoluteString == "https://x/2", "the same name on another channel is another video")
precondition(videos.videoCover(title: "Clip 2", channel: "Maker") == nil)
let shorts = try YouTubeMusicPage(Data(#"{"a":[{"shortsLockupViewModel":{"overlayMetadata":{"primaryText":{"content":"Short"}},"onTap":{"reelWatchEndpoint":{"videoId":"s1"}},"thumbnailViewModel":{"thumbnailViewModel":{"image":{"sources":[{"url":"https://x/3"}]}}}}},{"shortsLockupViewModel":{}}]}"#.utf8))
precondition(shorts.shorts(title: "Short").map(\.id) == ["s1"] && shorts.shorts(title: "Other").isEmpty)

precondition(WebSocketURLBuilder.buildURL(from: pc.baseURL, token: "a.b-c")?.absoluteString == "ws://MicIn.local:26538/api/v1/ws?token=a.b-c")
print("ok")
