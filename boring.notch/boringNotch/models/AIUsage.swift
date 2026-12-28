//
//  AIUsage.swift
//  boringNotch
//
//  How much of Claude and Codex is used, as CodexBar's command line tool tells it.
//

import Foundation

struct AIUsage: Decodable, Equatable {
    /// A limit that starts again after a while, such as five hours or a week.
    struct Window: Decodable, Equatable {
        let usedPercent: Double
        var windowMinutes: Int?
        var resetsAt: Date?
        /// CodexBar fills in a window that the service said nothing about.
        var isSyntheticPlaceholder: Bool?

        /// Nothing is used any more once the window has started again.
        func used(at date: Date) -> Int {
            if let resetsAt, resetsAt <= date { return 0 }
            return Int(min(max(usedPercent, 0), 100).rounded())
        }

        var name: String {
            guard let windowMinutes, windowMinutes > 0 else { return "โควตา" }
            if windowMinutes == 7 * 24 * 60 { return "สัปดาห์" }
            return windowMinutes < 24 * 60 ? "\(windowMinutes / 60) ชม." : "\(windowMinutes / (24 * 60)) วัน"
        }
    }

    let primary: Window?
    let secondary: Window?

    var windows: [Window] { [primary, secondary].compactMap { $0 }.filter { $0.isSyntheticPlaceholder != true } }

    /// The limit that is reached first is the one that counts.
    func used(at date: Date) -> Int { windows.map { $0.used(at: date) }.max() ?? 0 }

    /// Nil when CodexBar could not read it, or knows no limits.
    static func read(_ data: Data) -> AIUsage? {
        struct Answer: Decodable { let usage: AIUsage? }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let answers = (try? decoder.decode([Answer].self, from: data)) ?? []
        return answers.compactMap(\.usage).first { !$0.windows.isEmpty }
    }
}
