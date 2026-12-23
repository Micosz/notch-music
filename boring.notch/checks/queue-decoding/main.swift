// Checks reading the YouTube Music queue and pages, and the name this Mac connects with. Run from the repo root:
// swiftc -o /tmp/queue-check checks/queue-decoding/main.swift "boringNotch/MediaControllers/YouTube Music Controller/"YouTubeMusic{Models,Pages,Networking}.swift && /tmp/queue-check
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

let suite = "queue-decoding-check"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
let clientID = YouTubeMusicClientID.load(from: defaults, computer: "Mark’s Mac บ้าน/1")
precondition(clientID.wholeMatch(of: #/boringNotch-MarksMac1-[0-9A-F-]{36}/#) != nil, "the name says which computer it is and is safe in an address")
precondition(YouTubeMusicClientID.load(from: defaults, computer: "Renamed") == clientID, "the name is kept")
defaults.removePersistentDomain(forName: suite)
precondition(YouTubeMusicClientID.load(from: defaults, computer: "Mark’s Mac 1") != clientID, "every computer gets its own name")
defaults.removePersistentDomain(forName: suite)
print("ok")
