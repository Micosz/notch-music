// Checks reading what CodexBar tells about the AI services. Run from the repo root:
// swiftc -o /tmp/ai-usage-check checks/ai-usage/main.swift boringNotch/models/AIUsage.swift && /tmp/ai-usage-check
import Foundation

func read(_ json: String, for service: AIService = .claude) -> [AIUsageWindow] { AIUsageWindow.read(Data(json.utf8), for: service) }

let claude = read(#"""
[{"provider": "claude", "source": "web", "usage": {
  "primary": {"usedPercent": 91.6, "windowMinutes": 300, "resetsAt": "2026-12-28T15:00:00Z"},
  "secondary": {"usedPercent": 40, "windowMinutes": 10080, "resetsAt": "2027-01-01T15:00:00Z"},
  "tertiary": null, "updatedAt": "2026-12-28T13:00:00Z"}}]
"""#)
let reset = ISO8601DateFormatter().date(from: "2026-12-28T15:00:00Z")!
precondition(claude.map(\.name) == ["5 ชม.", "สัปดาห์"])
precondition(claude.left(at: reset - 1) == 8, "the limit that is reached first counts")
precondition(claude.left(at: reset) == 60, "a window that started again is full")

let antigravity = #"""
[{"provider": "antigravity", "usage": {"primary": {"usedPercent": 4, "windowMinutes": 300}, "secondary": {"usedPercent": 0}, "extraRateWindows": [
  {"id": "antigravity-quota-summary-gemini-5h", "title": "Gemini 5-hour", "window": {"usedPercent": 3.65, "windowMinutes": 300}, "usageKnown": true},
  {"id": "antigravity-quota-summary-gemini-weekly", "title": "Gemini weekly", "window": {"usedPercent": 20, "windowMinutes": 10080}},
  {"id": "antigravity-quota-summary-3p-5h", "title": "Claude 5-hour", "window": {"usedPercent": 50, "windowMinutes": 300, "resetsAt": null}},
  {"id": "antigravity-quota-summary-3p-weekly", "title": "Claude weekly", "window": {"usedPercent": 100, "windowMinutes": 10080}, "usageKnown": false}]}}]
"""#
precondition(read(antigravity, for: .gemini).map { $0.left(at: reset) } == [96, 80])
precondition(read(antigravity, for: .antigravity).map { $0.left(at: reset) } == [50], "an unknown limit is not shown as used up")

precondition(read(#"[{"provider": "claude", "usage": null, "error": {"message": "Not signed in"}}]"#).isEmpty)
precondition(read(#"[{"provider": "claude", "usage": {"primary": {"usedPercent": 0, "isSyntheticPlaceholder": true}, "secondary": null}}]"#).isEmpty, "a made up window is not shown")
precondition(read("").isEmpty && read("Error: no such command").isEmpty)
