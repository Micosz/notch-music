// Checks the cat and the dog. The number at the end is the same in windows/checks, so both computers draw the same. Run from the repo root:
// swiftc -o /tmp/pets-check checks/pets/main.swift boringNotch/components/Notch/PetScene.swift && /tmp/pets-check
import Foundation

// 20447 is Thursday, December 25, 2025
for monday in stride(from: 20444, to: 20444 + 7 * 60, by: 7) {
    precondition(Set((monday..<monday + 7).map(PetScene.game)).count == 7, "every game once a week")
}
precondition((20444..<20451).map(PetScene.game) != (20451..<20458).map(PetScene.game), "another order the next week")

let scene = PetScene(width: 179)
var sum: UInt32 = 2_166_136_261
for month in 1...12 {
    for moment in 0..<100 {
        scene.draw(at: 40000.3 + Double(moment) * 3.7, day: 20444 + month, month: month)
        precondition(scene.pixels.contains { $0 != 0 })
        for pixel in scene.pixels { sum = (sum ^ pixel) &* 16_777_619 }
    }
}
precondition(sum == 195818867, "\(sum): the same pictures as on Windows")

// The last evening of 2026 and the first moments of 2027, to be the same as in windows/checks too
let newYear = 20819, party = PetScene(width: 179)
var partySum: UInt32 = 2_166_136_261
for i in 0..<1200 {
    let moment = 86400 - 200 + Double(i) * 0.25
    if moment < 86400 { party.draw(at: moment, day: newYear - 1, month: 12) } else { party.draw(at: moment - 86400, day: newYear, month: 1) }
    for pixel in party.pixels { partySum = (partySum ^ pixel) &* 16_777_619 }
}
precondition(partySum == 838044260, "\(partySum): the New Year looks the same as on Windows")
print("ok")
