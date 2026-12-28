//
//  AIUsage.swift
//  boringNotch
//
//  How much is left of each AI service, as CodexBar's command line tool tells it.
//

import Foundation

enum AIService: String, CaseIterable, Identifiable {
    case claude, codex, gemini, antigravity

    var id: Self { self }
    var name: String { rawValue.capitalized }
    /// What CodexBar is asked for. Antigravity's answer has the limit of its Gemini models as well.
    var source: String { self == .gemini ? "antigravity" : rawValue }
}

/// A limit that starts again after a while, such as five hours or a week.
struct AIUsageWindow: Decodable, Equatable {
    let usedPercent: Double
    var windowMinutes: Int?
    var resetsAt: Date?
    /// CodexBar fills in a window that the service said nothing about.
    var isSyntheticPlaceholder: Bool?

    /// From 0 to 100. Everything is there again once the window has started anew.
    func left(at date: Date) -> Int {
        if let resetsAt, resetsAt <= date { return 100 }
        return 100 - Int(min(max(usedPercent, 0), 100).rounded())
    }

    var name: String {
        guard let windowMinutes, windowMinutes > 0 else { return "โควตา" }
        if windowMinutes == 7 * 24 * 60 { return "สัปดาห์" }
        return windowMinutes < 24 * 60 ? "\(windowMinutes / 60) ชม." : "\(windowMinutes / (24 * 60)) วัน"
    }

    /// Empty when CodexBar could not read it, or knows no limits.
    static func read(_ data: Data, for service: AIService) -> [AIUsageWindow] {
        struct Answer: Decodable { let usage: Usage? }
        struct Usage: Decodable { let primary, secondary: AIUsageWindow?; let extraRateWindows: [Named]? }
        struct Named: Decodable { let id: String; let window: AIUsageWindow; let usageKnown: Bool? }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let usage = (try? decoder.decode([Answer].self, from: data))?.compactMap(\.usage).first else { return [] }
        let windows: [AIUsageWindow?]
        switch service {
        case .claude, .codex: windows = [usage.primary, usage.secondary]
        case .gemini, .antigravity:
            windows = (usage.extraRateWindows ?? [])
                .filter { $0.id.hasPrefix("antigravity-quota-summary-\(service == .gemini ? "gemini" : "3p")-") && $0.usageKnown != false }
                .map(\.window)
        }
        return windows.compactMap { $0 }.filter { $0.isSyntheticPlaceholder != true }
    }
}

extension [AIUsageWindow] {
    /// The limit that is reached first is the one that counts.
    func left(at date: Date) -> Int { map { $0.left(at: date) }.min() ?? 0 }
}
