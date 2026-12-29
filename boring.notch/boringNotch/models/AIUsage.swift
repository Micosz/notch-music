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
    /// Claude's own app tells how much is used, the others how much is left.
    var showsUsed: Bool { self == .claude }
    func shown(left: Int) -> Int { showsUsed ? 100 - left : left }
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

/// What was used of a service on one day, as this Mac's logs tell.
struct AISpending: Equatable {
    struct Amount: Equatable {
        var tokens = 0
        /// At the API's prices, not what was paid. Nil while no price is known.
        var cost: Double?

        static func + (one: Amount, other: Amount) -> Amount {
            Amount(tokens: one.tokens + other.tokens, cost: one.cost == nil && other.cost == nil ? nil : (one.cost ?? 0) + (other.cost ?? 0))
        }
    }

    /// As in 2026-12-29, in this Mac's time zone.
    let day: String
    let total: Amount
    let models: [String: Amount]
    /// Written to the cache or read from it again, which is most of it. Nil when the day was shared with another service.
    let cached: Int?
    /// Sent for the first time.
    let sent: Int?

    /// Nil when CodexBar could not read it, and empty when nothing was used.
    static func read(_ data: Data, for service: AIService) -> [AISpending]? {
        struct Answer: Decodable { let daily: [Day]?; let error: Failure? }
        struct Failure: Decodable {}
        struct Day: Decodable {
            let date: String
            let inputTokens, cacheReadTokens, cacheCreationTokens, totalTokens: Int?
            let totalCost: Double?
            let modelBreakdowns: [Model]?
        }
        struct Model: Decodable { let modelName: String; let totalTokens: Int?; let cost: Double? }

        guard let answer = (try? JSONDecoder().decode([Answer].self, from: data))?.first, answer.error == nil, let days = answer.daily else { return nil }
        return days.compactMap { day in
            let all = day.modelBreakdowns ?? []
            // Antigravity's log has its Gemini models and the others in one
            let own = all.filter { service.source != "antigravity" || $0.modelName.hasPrefix("gemini") == (service == .gemini) }
            let models = Dictionary(own.map { ($0.modelName, Amount(tokens: $0.totalTokens ?? 0, cost: $0.cost)) }, uniquingKeysWith: +)
            let isShared = service.source == "antigravity" && (own.count < all.count || all.isEmpty)
            let total = isShared ? models.values.reduce(Amount(), +) : Amount(tokens: day.totalTokens ?? 0, cost: day.totalCost)
            guard total.tokens > 0 else { return nil }
            let cached = (day.cacheReadTokens ?? 0) + (day.cacheCreationTokens ?? 0)
            // Codex counts what it read again as sent, too
            let sent = max(0, (day.inputTokens ?? 0) - (service == .codex ? day.cacheReadTokens ?? 0 : 0))
            return AISpending(day: day.date, total: total, models: models, cached: isShared ? nil : cached, sent: isShared ? nil : sent)
        }
    }

    static func key(of date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension [AISpending] {
    var total: AISpending.Amount { map(\.total).reduce(AISpending.Amount(), +) }

    /// The most used first.
    var models: [(name: String, amount: AISpending.Amount)] {
        reduce(into: [String: AISpending.Amount]()) { $0.merge($1.models, uniquingKeysWith: +) }
            .map { (name: $0.key, amount: $0.value) }
            .sorted { ($0.amount.tokens, $1.name) > ($1.amount.tokens, $0.name) }
    }

    /// The last days up to this one, oldest first. Nothing on a day without use.
    func days(_ count: Int, until date: Date) -> [(date: Date, spending: AISpending?)] {
        let known = Dictionary(map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        return (0..<count).reversed().map { ago in
            let day = Calendar(identifier: .gregorian).date(byAdding: .day, value: -ago, to: date) ?? date
            return (date: day, spending: known[AISpending.key(of: day)])
        }
    }
}

extension Int {
    /// 814,660,605 as 814.7M
    var shortTokens: String {
        let (size, unit): (Double, String) = self >= 999_950_000 ? (1e9, "B") : self >= 999_950 ? (1e6, "M") : self >= 1000 ? (1e3, "K") : (1, "")
        return unit.isEmpty ? "\(self)" : String(format: "%.\(unit == "B" ? 2 : 1)f", Double(self) / size) + unit
    }
}
