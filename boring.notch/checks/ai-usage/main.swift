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
precondition(AIService.claude.shown(left: 60) == 40 && AIService.codex.shown(left: 60) == 60, "Claude is told as used")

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

// What was used
func spent(_ json: String, _ service: AIService) -> [AISpending]? { AISpending.read(Data(json.utf8), for: service) }
let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 1))!
let days = spent(#"""
[{"provider": "claude", "daily": [
  {"date": "2026-11-04", "inputTokens": 1, "outputTokens": 9, "totalTokens": 10, "modelBreakdowns": [{"modelName": "old", "totalTokens": 10}]},
  {"date": "2026-12-28", "inputTokens": 100, "outputTokens": 50, "cacheReadTokens": 800, "cacheCreationTokens": 50, "totalTokens": 1000, "totalCost": 2, "modelBreakdowns": [
    {"modelName": "a", "totalTokens": 300, "cost": 0.5}, {"modelName": "b", "totalTokens": 700, "cost": 1.5}]},
  {"date": "2026-12-29", "inputTokens": 5, "outputTokens": 5, "totalTokens": 600, "totalCost": 1, "modelBreakdowns": [{"modelName": "a", "totalTokens": 600, "cost": 1}]}]}]
"""#, .claude)!
precondition(days.total == .init(tokens: 1610, cost: 3))
precondition(days.models.map(\.name) == ["a", "b", "old"] && days.models[0].amount == .init(tokens: 900, cost: 1.5))
let month = days.days(30, until: now)
precondition(month.count == 30 && month.compactMap(\.spending).total.tokens == 1600 && month.last?.spending?.total.tokens == 600, "ends today, without older days")
precondition(month[28].spending?.cached == 850 && month[28].spending?.sent == 100)
let codex = spent(#"[{"daily": [{"date": "2026-12-28", "inputTokens": 100, "cacheReadTokens": 90, "outputTokens": 5, "totalTokens": 105}]}]"#, .codex)!
precondition(codex[0].sent == 10 && codex[0].cached == 90, "Codex counts the cache as sent")
let mixed = #"[{"daily": [{"date": "2026-12-28", "inputTokens": 7, "totalTokens": 30, "totalCost": 3, "modelBreakdowns": [{"modelName": "gemini-4-neon", "totalTokens": 20, "cost": 2}, {"modelName": "claude-x", "totalTokens": 10}]}]}]"#
precondition(spent(mixed, .gemini)!.total == .init(tokens: 20, cost: 2) && spent(mixed, .antigravity)!.total == .init(tokens: 10, cost: nil))
precondition(spent(mixed, .gemini)![0].sent == nil, "not known for one of two")
precondition(spent(#"[{"daily": []}]"#, .codex) == [] && spent("", .codex) == nil)
precondition(spent(#"[{"daily": [], "error": {"message": "no"}}]"#, .codex) == nil)
precondition([999, 1500, 999_960, 814_660_605, 1_273_046_304].map(\.shortTokens) == ["999", "1.5K", "1.0M", "814.7M", "1.27B"])
