// Checks reading the Dock's apps and how the icons move. Run from the repo root:
// swiftc -o /tmp/dock-check checks/dock/main.swift boringNotch/components/Notch/{DockView,WindowDropView,RecentAppsView,Motion,NotchShape}.swift boringNotch/XPCHelperClient/BoringNotchXPCHelperProtocol.swift && /tmp/dock-check
import Foundation

func tile(_ url: String?, _ id: String?) -> [String: Any] {
    ["tile-data": ["bundle-identifier": id as Any, "file-data": ["_CFURLString": url as Any]].compactMapValues { $0 }]
}
let apps = DockApp.pinned(in: [
    tile("file:///System/Applications/Calculator.app/", "com.apple.calculator"),
    tile("file:///Applications/Moved%20Away.app/", "com.apple.finder"),
    tile("file:///Applications/Deleted.app/", "nobody.has.this"),
    ["spacer-tile": true],
])
precondition(apps.map(\.bundleID) == ["com.apple.calculator", "com.apple.finder"])
precondition(apps[1].url.lastPathComponent == "Finder.app", "a moved app is found by its identifier")

let folders = DockApp.pinned(in: [tile("file:///Applications/", nil)])
precondition(folders.map(\.url.path) == ["/Applications"], "folders have no identifier")

let installed = try DockApp.contents(of: URL(fileURLWithPath: "/Applications")).map(\.lastPathComponent)
precondition(Set(["Safari.app", "Notes.app", "System Settings.app", "Utilities"]).isSubset(of: installed), "the apps of macOS are there")
precondition(Set(installed).count == installed.count, "nothing is listed twice")
let utilities = try DockApp.contents(of: URL(fileURLWithPath: "/Applications/Utilities")).map(\.lastPathComponent)
precondition(utilities.contains("Terminal.app"))

let finder = "com.apple.finder", clock = DockApp(url: URL(fileURLWithPath: "/System/Applications/Clock.app/"), bundleID: "com.apple.clock")
let kept = [tile("file:///Applications/Deleted.app/", "nobody.has.this"), tile("file:///System/Applications/Calculator.app/", "com.apple.calculator"),
            tile(DockApp.finder.url.absoluteString, finder)]
func order(_ tiles: [[String: Any]]) -> [String?] { tiles.map { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String } }
let added = DockApp.pinning(clock, before: DockApp.finder.url, in: kept)
precondition(order(added) == ["nobody.has.this", "com.apple.calculator", "com.apple.clock", finder], "nothing kept is lost, even what cannot be read")
precondition(DockApp.pinned(in: added).map(\.url).contains(clock.url), "what is written can be read again")
precondition(order(DockApp.pinning(clock, before: nil, in: added)) == ["nobody.has.this", "com.apple.calculator", finder, "com.apple.clock"], "moved, not doubled")
precondition(order(DockApp.pinning(clock, before: clock.url, in: added)) == order(added), "dropped on its own place")
let removed = DockApp.unpinning(clock, in: added)
precondition(order(removed) == ["nobody.has.this", "com.apple.calculator", finder], "unpinned without losing other or unreadable entries")
precondition(order(DockApp.unpinning(clock, in: removed)) == order(removed), "unpinning an app not in the Dock is a no-op")

precondition(FolderGrid.index(at: CGPoint(x: 5, y: 5), in: 1178) == 0 && FolderGrid.index(at: CGPoint(x: 1177, y: 70), in: 1178) == 31)
precondition(FolderGrid.index(at: CGPoint(x: 5, y: -1), in: 1178) == nil)
precondition([1, 16, 17].map { FolderGrid.rows(for: $0, in: 1178) } == [1, 1, 2])

precondition(DockWave.shift(at: 0) == 0, "the spot under the pointer stays")
let places = stride(from: -200.0, through: 200, by: 1).map { $0 + DockWave.shift(at: $0) }
precondition(zip(places, places.dropFirst()).allSatisfy { $0 < $1 }, "icons never swap places")
precondition(abs(DockWave.shift(at: DockWave.reach - 0.001) - DockWave.push) < 0.01, "no jump at the edge")

let recent = ["1", "2", "3", "4", "5", "6"].reduce(into: []) { $0 = RecentApps.adding($1, to: $0) }
precondition(RecentApps.adding("7", to: recent) == ["7", "6", "5", "4", "3", "2"], "a seventh recent app takes the place of the oldest")
precondition(RecentApps.adding("a", to: ["b", "a"]) == ["a", "b"], "an app used again comes first, and only once")

precondition(OpenTab.clean("Inbox - Gmail - Memory usage - 16.7 MB") == "Inbox - Gmail", "a tab's name comes without its memory")
precondition(OpenTab.clean("เพลง - การใช้งานหน่วยความจำ - 1,024 MB") == "เพลง" && OpenTab.clean("Docs - Report") == "Docs - Report")

func isOnYouTube(_ title: String, tabs: String..., window: String = "Zen") -> Bool {
    WindowDrop.showsYouTube(title, in: [OpenWindow(title: window, tabs: tabs.map { OpenTab(name: $0, isCurrent: false) })])
}
precondition(isOnYouTube("A  Clip", tabs: "Mail", "(3) A Clip - YouTube") && isOnYouTube("A Clip", tabs: "A Clip - YouTube - Audio playing"))
precondition(isOnYouTube("A Clip", window: "A Clip - YouTube — Zen Browser"), "with the tabs hidden, the window tells")
precondition(!isOnYouTube("A Film", tabs: "A Film", "A Clip - YouTube", "YouTube"), "a video on another site is not looked up")
precondition(!isOnYouTube("Film", tabs: "A Film - YouTube") && !isOnYouTube("A", tabs: "A Film - YouTube"), "part of a name is not enough")

let tabs = (0..<9).map { OpenTab(name: "\($0)", isCurrent: $0 == 4) }
var drop = WindowDrop(app: folders[0].url, process: .current, windows: [OpenWindow(title: "A", tabs: tabs), OpenWindow(title: "B", tabs: [])], middle: 0)
precondition(drop.hasChoice && drop.open == nil, "of two windows, neither is open yet")
let closed = drop.height
drop.open = 0
precondition(drop.height > closed && drop.height <= WindowDrop.tallest, "a long list scrolls")
drop.open = 1
precondition(drop.height == closed, "a window without tabs has no list")
precondition(WindowDrop(app: folders[0].url, process: .current, windows: [OpenWindow(title: "A", tabs: tabs)], middle: 0).open == 0, "the only window is open at once")
precondition(!WindowDrop(app: folders[0].url, process: .current, windows: [OpenWindow(title: "A", tabs: [])], middle: 0).hasChoice)
print("ok")
