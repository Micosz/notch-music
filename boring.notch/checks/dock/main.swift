// Checks reading the Dock's apps and how the icons move. Run from the repo root:
// swiftc -o /tmp/dock-check checks/dock/main.swift boringNotch/components/Notch/{DockView,RecentAppsView,Motion,NotchShape}.swift && /tmp/dock-check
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

precondition([1, 16, 17].map { FolderGrid.rows(for: $0, in: 1178) } == [1, 1, 2])

precondition(DockWave.shift(at: 0) == 0, "the spot under the pointer stays")
let places = stride(from: -200.0, through: 200, by: 1).map { $0 + DockWave.shift(at: $0) }
precondition(zip(places, places.dropFirst()).allSatisfy { $0 < $1 }, "icons never swap places")
precondition(abs(DockWave.shift(at: DockWave.reach - 0.001) - DockWave.push) < 0.01, "no jump at the edge")

let recent = ["1", "2", "3", "4", "5", "6"].reduce(into: []) { $0 = RecentApps.adding($1, to: $0) }
precondition(RecentApps.adding("7", to: recent) == ["7", "6", "5", "4", "3", "2"], "a seventh recent app takes the place of the oldest")
precondition(RecentApps.adding("a", to: ["b", "a"]) == ["a", "b"], "an app used again comes first, and only once")
print("ok")
