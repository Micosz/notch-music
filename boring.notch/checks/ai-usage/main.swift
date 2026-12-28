// Checks reading what CodexBar tells about Claude and Codex. Run from the repo root:
// swiftc -o /tmp/ai-usage-check checks/ai-usage/main.swift boringNotch/models/AIUsage.swift && /tmp/ai-usage-check
import Foundation

func read(_ json: String) -> AIUsage? { AIUsage.read(Data(json.utf8)) }

let usage = read(#"""
[{"provider": "claude", "source": "web", "usage": {
  "primary": {"usedPercent": 91.6, "windowMinutes": 300, "resetsAt": "2026-12-28T15:00:00Z"},
  "secondary": {"usedPercent": 40, "windowMinutes": 10080, "resetsAt": "2027-01-01T15:00:00Z"},
  "tertiary": null, "updatedAt": "2026-12-28T13:00:00Z"}}]
"""#)!
let reset = ISO8601DateFormatter().date(from: "2026-12-28T15:00:00Z")!
precondition(usage.windows.map(\.name) == ["5 ชม.", "สัปดาห์"])
precondition(usage.used(at: reset - 1) == 92, "the limit that is reached first counts")
precondition(usage.used(at: reset) == 40, "a window that started again is empty")

precondition(read(#"[{"provider": "claude", "usage": null, "error": {"message": "Not signed in"}}]"#) == nil)
precondition(read(#"[{"provider": "claude", "usage": {"primary": {"usedPercent": 0, "isSyntheticPlaceholder": true}, "secondary": null}}]"#) == nil, "a made up window is not shown")
precondition(read("") == nil && read("Error: no such command") == nil)
