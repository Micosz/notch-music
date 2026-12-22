// Checks reading the YouTube Music queue. Run from the repo root:
// swiftc -o /tmp/queue-check checks/queue-decoding/main.swift "boringNotch/MediaControllers/YouTube Music Controller/YouTubeMusicModels.swift" && /tmp/queue-check
import Foundation

func songs(_ json: String) throws -> [YouTubeMusicQueueItem] {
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
print("ok")
