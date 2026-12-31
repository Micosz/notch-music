// Checks the moon at startup and before a song. windows/checks checks the same. Run from the repo root:
// swiftc -o /tmp/moon-check checks/moon/main.swift boringNotch/components/Notch/Moon.swift && /tmp/moon-check
import Foundation

let size = CGSize(width: 327, height: 32)
precondition(Moon.pixels(at: 0, filling: size, corner: 14).isEmpty && Moon.pixels(at: 1, filling: .zero, corner: 14).isEmpty, "nothing at first, or without a notch")
let crescent = Moon.pixels(at: 1.34, filling: size, corner: 14)
precondition(crescent.count < 66 * 7 && Moon.crescent.allSatisfy { cell in
    crescent.contains { abs($0.minX - Double(cell.x) * 5) < 0.01 && abs($0.minY - Moon.depth - Double(cell.y) * 5) < 0.01 }
}, "the whole crescent is there, and the round corners stay free")
let notch = Moon.pixels(at: Moon.assembly, filling: size, corner: 14)
precondition(notch.allSatisfy { $0.minX >= -163.51 && $0.maxX <= 164.01 && $0.minY >= 0 && $0.maxY <= 32.51 }, "no square outside the notch")
precondition(Set(notch.map { "\($0.minX.rounded()) \($0.minY.rounded())" }).count == notch.count, "each has its own place")

func lit(_ phase: Double) -> Int {
    var count = 0
    for y in -11...11 {
        for x in -11...11 where [.light, .crater].contains(Moon.shade(x: x, y: y, phase: phase)) { count += 1 }
    }
    return count
}
precondition(lit(0) < 12 && lit(0.3) < lit(0.6) && lit(0.6) < lit(0.9) && lit(1) == 401, "\(lit(0)) \(lit(1)): fills up")
precondition(Moon.phase(waited: 30) < 0.83 && Moon.phase(waited: 30, sinceFull: 0.35) == 1, "full only with the song")
precondition(Moon.width(sinceFull: 0.4) == 1 && abs(Moon.width(sinceFull: Moon.setting)) < 0.001, "turns away at the end")
print("ok")
