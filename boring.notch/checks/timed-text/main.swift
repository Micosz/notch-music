// Checks which subtitle or lyric is shown when. Run from the repo root:
// swiftc -o /tmp/timed-text-check checks/timed-text/main.swift boringNotch/models/TimedText.swift && /tmp/timed-text-check
import Foundation

func line(_ start: Double, _ end: Double, _ text: String) -> TimedLine { TimedLine(start: start, end: end, text: text) }

var text = TimedText(lines: [line(1, 3, "Hello"), line(5, 7, "Bye")])
precondition(text.shown(at: 0) == [] && text.shown(at: 4) == [] && text.shown(at: 7) == [], "nothing while nothing is said")
precondition(text.shown(at: 1) == ["Hello"] && text.shown(at: 6) == ["Bye"] && text.shown(at: 2.9) == ["Hello"], "also after jumping back")
text.thai = [line(1, 3.5, "สวัสดี"), line(5, 7, "Bye")]
precondition(text.shown(at: 2) == ["Hello", "สวัสดี"], "Thai comes second")
precondition(text.shown(at: 6) == ["Bye"], "the same words are not shown twice")
precondition(TimedText().shown(at: 2) == [])

let long = "we are going to talk about how people learn things and why most of them forget it all within a single week"
let thai = "เราจะพูดถึงวิธีที่ผู้คนเรียนรู้สิ่งต่างๆ และเหตุใดส่วนใหญ่จึงลืมทุกอย่างภายในหนึ่งสัปดาห์"
let both = TimedText(lines: [line(0, 6, long)], thai: [line(0, 6, thai)])
let turns = [1.0, 3, 5].map(both.shown)
precondition(turns.map { $0[0] }.joined(separator: " ") == long, "a long line is shown in turns, without losing a word")
precondition(turns.map { $0[1] }.joined().filter { $0 != " " } == thai.filter { $0 != " " } && turns.allSatisfy { $0.allSatisfy { $0.count <= 50 } })
precondition(TimedText(lines: [line(0, .infinity, long)]).shown(at: 99) == [String(long.suffix(long.count - long.distance(from: long.startIndex, to: long.range(of: "and why")!.lowerBound)))])

let sung = FoundLyrics.lines(of: "[ar: Someone]\n[00:10.50] One\n[00:12.00]\n[01:02.345] Two\r\n[00:20.00][00:30.00] Again\nno time")
precondition(sung.map(\.text) == ["One", "Again", "Again", "Two"] && sung.map(\.start) == [10.5, 20, 30, 62.345])
precondition(sung[0].end == 12 && sung[1].end == 30 && sung[3].end == .infinity, "a line ends with the next time")
precondition(FoundLyrics.lines(of: "just words\nwithout times").isEmpty)

let found = try JSONDecoder().decode([FoundLyrics].self, from: Data(#"""
[{"duration":300.0,"syncedLyrics":"[00:01.00] Live"},{"duration":200.0,"syncedLyrics":null},{"duration":201.4,"syncedLyrics":"[00:01.00] Album"},{"plainLyrics":"x"}]
"""#.utf8))
precondition(FoundLyrics.lines(in: found, lasting: 200).map(\.text) == ["Album"], "as long as the song and with times")
precondition(FoundLyrics.lines(in: found, lasting: 0).isEmpty && FoundLyrics.lines(in: found, lasting: 250).isEmpty)
print("ok")
