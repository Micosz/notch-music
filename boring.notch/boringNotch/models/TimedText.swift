//
//  TimedText.swift
//  boringNotch
//

import Foundation

/// A caption, or a line of a song, with its times in seconds.
struct TimedLine: Decodable, Equatable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

/// What is said or sung, and the same in Thai.
struct TimedText: Equatable {
    var lines: [TimedLine] = []
    var thai: [TimedLine] = []
    /// Whether the Thai lines are for this Mac to translate.
    var needsThai = false

    /// The original line and the Thai one below it. Just one when they are the same, none while nothing is said.
    func shown(at time: Double) -> [String] {
        var due = [lines, thai].compactMap { list in
            list.last { $0.start <= time }.flatMap { time < $0.end ? $0 : nil }
        }
        if due.count == 2 && due[0].text == due[1].text { due.removeLast() }
        // Alone, a line has the room of both
        let room = due.count == 1 ? 88 : 44
        let parts = due.map { ($0.width + room - 1) / room }.max() ?? 1
        return due.map { $0.part(at: time, of: parts) }
    }
}

extension TimedLine {
    /// About how many Latin letters fit in the same space. Chinese, Japanese and Korean ones are twice as wide.
    fileprivate var width: Int { text.reduce(0) { $0 + ($1.unicodeScalars.first!.value >= 0x1100 ? 2 : 1) } }

    /// A line too long to read at once is shown in turns, cut between words.
    fileprivate func part(at time: Double, of count: Int) -> String {
        guard count > 1 else { return text }
        var words: [String.Index] = []
        // Also finds the words of languages without spaces
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            words.append(range.lowerBound)
        }
        let cut = { (index: Int) -> String.Index in
            let ideal = text.count * index / count
            return words.min { abs(text.distance(from: text.startIndex, to: $0) - ideal) < abs(text.distance(from: text.startIndex, to: $1) - ideal) } ?? text.startIndex
        }
        // The last line of a song has no end
        let progress = (time - start) / min(end - start, 10)
        let index = min(Int(progress * Double(count)), count - 1)
        let part = text[(index == 0 ? text.startIndex : cut(index))..<(index == count - 1 ? text.endIndex : cut(index + 1))]
        return part.trimmingCharacters(in: .whitespaces)
    }
}

/// One answer of LRCLIB, which often knows several versions of a song.
struct FoundLyrics: Decodable, Sendable {
    let duration: Double?
    let syncedLyrics: String?

    static func search(title: String, artist: String) async -> [FoundLyrics] {
        var address = URLComponents(string: "https://lrclib.net/api/search")!
        address.queryItems = [("track_name", title), ("artist_name", artist)].map { name, value in
            URLQueryItem(name: name, value: value
                .folding(options: .diacriticInsensitive, locale: .current)
                .replacingOccurrences(of: "\u{FFFD}", with: ""))
        }
        // A plus sign would be read as a space
        address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = address.url, let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return (try? JSONDecoder().decode([FoundLyrics].self, from: data)) ?? []
    }

    /// The lines of the version that is as long as the song. Another version would be out of step.
    static func lines(in found: [FoundLyrics], lasting duration: Double) -> [TimedLine] {
        found.lazy
            .filter { abs(($0.duration ?? -.infinity) - duration) <= 2 }
            .map { lines(of: $0.syncedLyrics ?? "") }
            .first { !$0.isEmpty } ?? []
    }

    /// Reads "[01:02.34] words". A time without words ends the line before it.
    static func lines(of lyrics: String) -> [TimedLine] {
        let time = #/\[(\d+):(\d{2}(?:\.\d+)?)\]/#
        let marks = lyrics.split(whereSeparator: \.isNewline).flatMap { line in
            let text = line.replacing(time, with: "").trimmingCharacters(in: .whitespaces)
            // A repeated line can have all its times in front
            return line.matches(of: time).map { (start: Double($0.1)! * 60 + Double($0.2)!, text: text) }
        }.sorted { $0.start < $1.start }
        return marks.indices.compactMap { index in
            guard !marks[index].text.isEmpty else { return nil }
            let end = index + 1 < marks.count ? marks[index + 1].start : .infinity
            return TimedLine(start: marks[index].start, end: end, text: marks[index].text)
        }
    }
}
