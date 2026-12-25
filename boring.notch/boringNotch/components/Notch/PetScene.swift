import Foundation

/// The cat and the dog, drawn pixel by pixel. The date decides everything: the month gives the scene,
/// the day one of seven games. Between the two they rest, the cat in its cat tree and the dog in its kennel.
/// Windows draws the same in PetScene.cs; the checks compare the two.
final class PetScene {
    static let height = 18
    private let ground = height - 1

    private enum Pose { case stand, walk, run, sit, paw, sleep }
    private enum Hat { case party, flower, glasses, straw, coat, witch, santa }
    private static let hats: [Hat?] =
        [.party, .flower, .glasses, .flower, .straw, nil, .coat, nil, nil, .witch, nil, .santa]

    private let white: UInt32 = 0xFFFFFF, pink: UInt32 = 0xFF6FAE, red: UInt32 = 0xE8323C, orange: UInt32 = 0xFF8A1F
    private let grass: UInt32 = 0x4E9D4A, wood: UInt32 = 0xA0703C, slate: UInt32 = 0x5A6488

    let width: Int
    /// 0xAARRGGBB, row by row. Clear where nothing is drawn.
    private(set) var pixels: [UInt32]
    private let middle: Double
    private var time = 0.0
    private var hat: Hat?
    private var month = 1, game = 0

    /// What the two do between leaving their houses and being back, in seconds after midnight.
    private struct Outing {
        var start = 0.0, catLeaves = 0.0, dogLeaves = 0.0, begin = 0.0, end = 0.0, done = 0.0
        var catFrom = 0.0, dogFrom = 0.0, catTo = 0.0, dogTo = 0.0
    }
    private var outing = Outing()
    private var day = -1, count = 0
    /// Where the two were drawn last. Looking ahead moves them without drawing.
    private var catX = 0.0, dogX = 0.0
    private var isLookingAhead = false
    /// Who is between the house and the play, when what is still in the house can only be seen through the door.
    private var isCatWalking = false, isDogWalking = false

    /// The left edges of the cat tree, 28 wide, and the kennel, 24 wide: a little in from the corners.
    private let tree: Int, kennel: Int
    private var catDoor: Int { tree + 14 }
    private var dogDoor: Int { kennel + 7 }
    private static let doorTop = height - 11, doorWidth = 10

    private static let speed = 30.0
    private var catHome: Double { Double(catDoor - 12) }
    private var dogHome: Double { Double(dogDoor + Self.doorWidth + 12) }

    init(width: Int) {
        self.width = width
        pixels = Array(repeating: 0, count: width * Self.height)
        middle = Double(width / 2)
        tree = width / 11
        kennel = width - width / 11 - 24
    }

    /// The seven games in this week's order, a different one each day. Days are counted from 1970.
    static func game(onDay day: Int) -> Int {
        let week = (day + 3) / 7
        let order = (0..<7).map { (game: $0, chance: chance(Double(week * 7 + $0))) }.sorted { $0.chance < $1.chance }
        return order[(day + 3) % 7].game
    }

    /// One outing with the month's scene, the next with the day's game. How long each part takes is up to chance,
    /// but the same for everyone on that day. moment in seconds since midnight.
    func draw(at moment: Double, day: Int, month: Int) {
        set(day, month)
        if day != self.day || moment < outing.start {
            let isNewYear = Self.isNewYear(day, month)
            (self.day, count) = (day, isNewYear ? Self.party : 0)
            outing = isNewYear ? planParty(0, 0) : plan(0, 0)
        }
        while moment >= outing.done {
            count += 1
            var next = plan(count, outing.done)
            // On the last evening the two stay home rather than be out when the countdown calls
            if Self.isNewYear(day + 1, month % 12 + 1) && next.done > Self.partyStart {
                (next, count) = (planParty(outing.done, Self.midnight), Self.party)
            }
            outing = next
        }
        if count == Self.party { hat = .party }

        time = moment
        clear()
        drawBack(month, time)
        let isCatHome = time < outing.catLeaves || time >= outing.end + way(outing.catTo, catHome)
        let isDogHome = time < outing.dogLeaves || time >= outing.end + way(outing.dogTo, dogHome)
        drawTree(isCatHome)
        drawKennel(isDogHome)
        if time >= outing.begin && time < outing.end {
            play(count, time - outing.begin, outing.end - outing.begin)
        } else {
            isCatWalking = true
            if !isCatHome { walk(true, outing.catLeaves, catHome, outing.catFrom, outing.catTo) }
            (isCatWalking, isDogWalking) = (false, true)
            if !isDogHome { walk(false, outing.dogLeaves, dogHome, outing.dogFrom, outing.dogTo) }
            isDogWalking = false
        }
    }

    /// For those who want no animations: most of the month's scene done.
    func drawStill(day: Int, month: Int) {
        set(day, month)
        time = 0.6
        clear()
        drawBack(month, 30)
        drawTree(false)
        drawKennel(false)
        play(0, 35, 50)
    }

    private func set(_ day: Int, _ month: Int) {
        if day != self.day { game = Self.game(onDay: day) }
        self.month = month
        hat = Self.hats[month - 1]
    }

    private func clear() {
        for index in pixels.indices { pixels[index] = 0 }
    }

    private func way(_ from: Double, _ to: Double) -> Double { abs(from - to) / Self.speed }

    private func play(_ count: Int, _ t: Double, _ length: Double) {
        if count == Self.party { return drawParty(t) }
        if count % 2 == 0 { drawScene(month, t, t / length) } else { drawGame(game, t) }
    }

    /// Ten to fifteen seconds in the house, each its own, then 45 to 60 of play.
    private func plan(_ count: Int, _ start: Double) -> Outing {
        let seed = (day % 1000 * 2000 + count) * 3
        let length = 45 + 15 * chance(seed)
        var plan = Outing(start: start, catLeaves: start + 10 + 5 * chance(seed + 1), dogLeaves: start + 10 + 5 * chance(seed + 2))
        isLookingAhead = true
        play(count, 0, length)
        (plan.catFrom, plan.dogFrom) = (catX, dogX)
        play(count, length, length)
        (plan.catTo, plan.dogTo) = (catX, dogX)
        isLookingAhead = false
        plan.begin = max(plan.catLeaves + way(catHome, plan.catFrom), plan.dogLeaves + way(dogHome, plan.dogFrom))
        plan.end = plan.begin + length
        plan.done = plan.end + max(way(plan.catTo, catHome), way(plan.dogTo, dogHome))
        return plan
    }

    // MARK: - New Year: ten seconds counted down together, then the new year among fireworks

    private static let party = -1
    private static let midnight = 86400.0, partyStart = midnight - 20, partyLength = 30.0

    /// Days are counted from 1970, whatever the time zone. The system's own calendar may count other years.
    private static func date(_ day: Int) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86400))
    }

    private static func isNewYear(_ day: Int, _ month: Int) -> Bool {
        guard month == 1 else { return false }
        let date = Self.date(day)
        return date.month == 1 && date.day == 1
    }

    /// Before midnight the year has yet to turn, so the play has no end. After it, the two are already there.
    private func planParty(_ start: Double, _ midnight: Double) -> Outing {
        let (cat, dog) = (middle - 32, middle + 32)
        let isEve = midnight > 0
        let leaves = isEve ? Self.partyStart : 0
        let end = isEve ? Double.greatestFiniteMagnitude : Self.partyLength
        let done = isEve ? end : end + max(way(cat, catHome), way(dog, dogHome))
        return Outing(start: start, catLeaves: leaves, dogLeaves: leaves, begin: isEve ? midnight - 10 : 0, end: end, done: done,
                      catFrom: cat, dogFrom: dog, catTo: cat, dogTo: dog)
    }

    private static let digits = [
        ["xxx", "x.x", "x.x", "x.x", "xxx"], [".x.", "xx.", ".x.", ".x.", "xxx"], ["xxx", "..x", "xxx", "x..", "xxx"],
        ["xxx", "..x", "xxx", "..x", "xxx"], ["x.x", "x.x", "xxx", "..x", "..x"], ["xxx", "x..", "xxx", "..x", "xxx"],
        ["xxx", "x..", "xxx", "x.x", "xxx"], ["xxx", "..x", ".x.", ".x.", ".x."], ["xxx", "x.x", "xxx", "x.x", "xxx"],
        ["xxx", "x.x", "xxx", "..x", "xxx"]
    ]
    private static let bright: [UInt32] = [0xFFE066, 0xFF6FAE, 0x6FD8FF, 0x8BE07A]

    /// Digits in the middle, each dot size pixels wide, in one colour or a different one each.
    private func drawNumber(_ number: Int, _ y: Int, _ size: Int, _ color: Int?) {
        let digits = String(number).compactMap(\.wholeNumberValue)
        let left = Int(middle) - (digits.count * 4 - 1) * size / 2
        for (i, digit) in digits.enumerated() {
            for (row, dots) in Self.digits[digit].enumerated() {
                for (column, dot) in dots.enumerated() where dot == "x" {
                    block(left + (i * 4 + column) * size, y + row * size, size, size, Self.bright[(color ?? i) % 4])
                }
            }
        }
    }

    private func drawParty(_ t: Double) {
        let c = middle
        if month == 12 {
            let left = 10 - min(max(step(t), 0), 9), beat = rest(t, 1)
            let up = beat < 0.4 ? sin(beat / 0.4 * 3.14) * 4 : 0
            drawNumber(left, beat < 0.15 ? 0 : 1, 3, left)
            cat(c - 32, 1, .stand, up: up)
            dog(c + 32, -1, .stand, up: up)
            return
        }
        for (i, place) in [-58.0, 58, -78, 78, -68, 68].enumerated() {
            let age = rest(t + Double(i) * 0.55, 2.2)
            if age < 0.6 {
                box(c + place, Double(ground) - age * 22, 1, 3, white)
            } else if age < 1.6 {
                for spark in 0..<10 {
                    let angle = Double(spark) * 0.628
                    box(c + place + cos(angle) * (age - 0.6) * 11, 7 + sin(angle) * (age - 0.6) * 8, 1, 1,
                        spark % 2 == 1 ? Self.bright[i % 4] : white)
                }
            }
        }
        drawNumber(Self.date(day).year ?? 0, 6, 2, nil)
        cat(c - 32, 1, .stand, up: hop(t))
        dog(c + 32, -1, .stand, up: hop(t + 0.5))
    }

    /// Out of the house and to where the play begins, where the first one waits for the other, or back.
    private func walk(_ isCat: Bool, _ leaves: Double, _ home: Double, _ from: Double, _ to: Double) {
        let goesHome = time >= outing.end
        let (start, target, since) = goesHome ? (to, home, time - outing.end) : (home, from, time - leaves)
        if since >= way(start, target) {
            pet(isCat, target, isCat ? 1 : -1, .sit, 0)
        } else {
            let direction = target > start ? 1 : -1
            pet(isCat, start + Double(direction) * since * Self.speed, direction, .walk, 0)
        }
    }

    // MARK: - The houses. The two walk past in front of them, and sit in the door while they are home

    /// The rounded top of a door: how far it is in from the sides, row by row.
    private static func arch(_ row: Int) -> Int { row == 0 ? 3 : row == 1 ? 1 : 0 }

    private func drawDoor(_ x: Int, _ color: UInt32) {
        for row in 0..<10 { block(x + Self.arch(row), Self.doorTop + row, Self.doorWidth - 2 * Self.arch(row), 1, color) }
    }

    /// A post to scratch, a board to lie on with a ball below it, and a box with ears and a round door.
    private func drawTree(_ isHome: Bool) {
        let plush: UInt32 = 0xA99BC4, trim: UInt32 = 0xD9CCEB, sisal: [UInt32] = [0xE0BD85, 0xB98F57]
        for row in (ground - 11)..<(ground - 1) { block(tree + 5, row, 3, 1, sisal[row % 2]) }
        block(tree, ground - 13, 11, 2, plush)
        block(tree, ground - 14, 11, 1, trim)
        block(tree + 1, ground - 11, 1, 4, 0x8A8A99)
        block(tree + round(sin(time * 2)), ground - 7, 3, 3, pink)

        block(tree + 11, ground - 12, 16, 11, plush)
        block(tree + 11, ground - 13, 16, 1, trim)
        for ear in [tree + 11, tree + 22] {
            block(ear, ground - 14, 5, 1, plush)
            block(ear + 1, ground - 15, 3, 1, plush)
            block(ear + 2, ground - 16, 1, 1, plush)
            block(ear + 2, ground - 14, 1, 1, 0xFF9FC0)
        }
        block(catDoor + 2, Self.doorTop - 1, Self.doorWidth - 4, 1, trim)
        block(catDoor, Self.doorTop, Self.doorWidth, 2, trim)
        drawDoor(catDoor, 0x2A2030)
        block(tree, ground - 1, 28, 1, trim)
        if isHome {
            picture(Double(catDoor + 1), Double(ground - 7), ["c......c", "cc....cc", "cccccccc", "c.cccc.c", "cccnnccc", "cccccccc"],
                    ["c": 0xF4A04E, "n": 0xE0707A])
            if isAwake(0) { drawEyes(catDoor + 2, ground - 5) }
        }
        guard month == 12 else { return }
        block(tree, ground - 15, 11, 1, white)
        block(tree + 16, ground - 14, 6, 1, white)
    }

    /// Planks under a pointed roof, an arched door and a bone in a bowl outside.
    private func drawKennel(_ isHome: Bool) {
        let plank: UInt32 = 0xC98B4E, gap: UInt32 = 0xA66E38, roof: UInt32 = 0xD0433B, edge: UInt32 = 0x9E2C2A
        for row in 0..<15 {
            let half = min(10, 1 + row * 4 / 3)
            block(kennel + 12 - half, ground - 15 + row, half * 2, 1, row % 4 == 3 ? gap : plank)
        }
        for row in 0..<10 {
            let slope = row * 4 / 3
            block(kennel + 11 - slope, ground - 16 + row, 3, 1, roof)
            block(kennel + 10 + slope, ground - 16 + row, 3, 1, roof)
        }
        block(kennel - 1, ground - 7, 3, 1, edge)
        block(kennel + 22, ground - 7, 3, 1, edge)
        drawDoor(dogDoor, 0x2E1E16)
        picture(Double(kennel + 26), Double(ground - 5), ["x....x", "xxxxxx", "x....x"], ["x": white])
        block(kennel + 25, ground - 2, 9, 2, 0x4FA3E0)
        if isHome {
            picture(Double(dogDoor + 1), Double(ground - 7), [".cccccc.", "pccccccp", "p.cccc.p", "pccnnccp", "pccccccp", ".cccccc."],
                    ["c": 0xF6EAD8, "p": 0xA8683C, "n": 0x1C1418])
            if isAwake(4) { drawEyes(dogDoor + 2, ground - 5) }
        }
        guard month == 12 else { return }
        for row in 0..<6 {
            let slope = row * 4 / 3
            block(kennel + 11 - slope, ground - 17 + row, 2, 1, white)
            block(kennel + 11 + slope, ground - 17 + row, 2, 1, white)
        }
    }

    /// Now and then the one in the door dozes off for a moment.
    private func isAwake(_ shift: Int) -> Bool { (step(time) + shift) % 9 > 2 }

    private func drawEyes(_ x: Int, _ y: Int) {
        block(x, y, 1, 2, 0x1C1418)
        block(x + 5, y, 1, 2, 0x1C1418)
    }

    // MARK: - Drawing

    private static func chance(_ seed: Double) -> Double {
        let value = sin(seed * 127.1) * 43758.5
        return value - value.rounded(.down)
    }

    private func chance(_ seed: Int) -> Double { Self.chance(Double(seed)) }
    private func round(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }
    private func step(_ value: Double) -> Int { Int(value.rounded(.down)) }
    private func rest(_ value: Double, _ divisor: Double) -> Double { value.truncatingRemainder(dividingBy: divisor) }
    private func hop(_ time: Double, speed: Double = 5, height: Double = 3) -> Double { max(0, sin(time * speed)) * height }

    private func box(_ x: Double, _ y: Double, _ w: Int, _ h: Int, _ color: UInt32) {
        if isLookingAhead { return }
        let (left, top) = (round(x), round(y))
        let (rows, columns) = (max(0, top)..<max(0, top, min(Self.height, top + h)), max(0, left)..<max(0, left, min(width, left + w)))
        for row in rows {
            for column in columns where isSeen(column, row) { pixels[row * width + column] = 0xFF00_0000 | color }
        }
    }

    private func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: UInt32) { box(Double(x), Double(y), w, h, color) }

    /// Not yet out of the door, or in the door and not above it.
    private func isSeen(_ column: Int, _ row: Int) -> Bool {
        guard isCatWalking || isDogWalking else { return true }
        let inside = isCatWalking ? column - catDoor : dogDoor + Self.doorWidth - 1 - column
        if inside >= Self.doorWidth { return true }
        let arch = Self.arch(row - Self.doorTop)
        return row >= Self.doorTop && inside >= arch && inside < Self.doorWidth - arch
    }

    /// A box as wide as the strip.
    private func floor(_ color: UInt32, y: Int? = nil, height: Int = 1) { box(0, Double(y ?? ground), width, height, color) }

    private func picture(_ x: Double, _ y: Double, _ rows: [String], _ colors: [Character: UInt32]) {
        for (row, line) in rows.enumerated() {
            for (column, key) in line.enumerated() {
                if let color = colors[key] { box(x + Double(column), y + Double(row), 1, 1, color) }
            }
        }
    }

    private func ball(_ x: Double, _ y: Double, _ radius: Int, _ color: UInt32, _ shade: UInt32? = nil) {
        let size = Double(radius)
        for row in -radius...radius {
            let half = round((size * size + size * 0.8 - Double(row * row)).squareRoot())
            box(x - Double(half), y + Double(row), half * 2 + 1, 1, Double(row) > size * 0.35 ? shade ?? color : color)
        }
    }

    private func fall(_ t: Double, _ count: Int, _ speed: Double, _ colors: [UInt32], _ sway: Double, _ w: Int = 1, _ h: Int = 1) {
        for i in 0..<amount(count) {
            let y = rest(chance(i) * Double(Self.height) * 3 + t * speed * (0.7 + chance(i + 9) * 0.6), Double(Self.height + 4)) - 3
            let x = rest(chance(i + 50) * Double(width) + sin(t * 1.5 + Double(i)) * sway + Double(width), Double(width))
            box(x, y, w, h, colors[i % colors.count])
        }
    }

    /// As many on every width as there are on 185 pixels.
    private func amount(_ count: Int) -> Int { Int((Double(count * width) / 185).rounded(.up)) }

    // MARK: - The two of them

    private func cat(_ x: Double, _ direction: Int, _ pose: Pose, up: Double = 0) { pet(true, x, direction, pose, up) }
    private func dog(_ x: Double, _ direction: Int, _ pose: Pose, up: Double = 0) { pet(false, x, direction, pose, up) }

    /// One long flat block with legs. x is the middle, direction the way it faces.
    private func pet(_ isCat: Bool, _ x: Double, _ direction: Int, _ pose: Pose, _ up: Double) {
        if isCat { catX = x } else { dogX = x }
        let frame = step((time + (isCat ? 0 : 0.4)) * 8)
        let (middle, bottom) = (round(x), ground - round(up))
        func part(_ left: Int, _ top: Int, _ w: Int, _ h: Int, _ color: UInt32) {
            box(Double(direction > 0 ? middle + left : middle - left - w), Double(bottom + top), w, h, color)
        }

        let coat: UInt32 = isCat ? 0xF4A04E : 0xF6EAD8, patch: UInt32 = isCat ? 0xD5762C : 0xA8683C, dark: UInt32 = 0x1C1418
        let lies = pose == .sleep, sits = pose == .sit || pose == .paw, goes = pose == .walk || pose == .run
        let isOdd = frame % 2 == 1
        let bob = lies ? (frame % 12 < 6 ? 2 : 1) : goes && isOdd ? -1 : 0
        let tail = bob + (sits ? 2 : 0)
        let wags = frame % 4 < 2

        if lies {
            part(-10, isCat ? -2 : -3, isCat ? 3 : 2, 2, patch)
        } else if isCat {
            part(-10, -7 + tail, 2, 2, coat)
            part(wags ? -11 : -12, -10 + tail, 2, 3, patch)
        } else {
            part(-10, (wags ? -10 : -8) + tail, 2, 3, patch)
        }

        if sits {
            part(-8, -6, 8, 6, coat)
            part(-4, -7, 4, 6, coat)
            part(-1, -8, 9, 6, coat)
        } else {
            part(-8, -8 + bob, 16, lies ? 8 - bob : 6, coat)
        }
        let back = sits ? 2 : bob
        if isCat {
            part(-6, -8 + back, 1, 3, patch)
            part(-3, -8 + back, 1, 3, patch)
        } else {
            part(-7, -8 + back, 5, 3, patch)
        }

        if !lies {
            let legs = sits ? [2, 5] : [-8, -5, 2, 5]
            for (index, leg) in legs.enumerated() {
                let steps = goes && (frame + index) % 2 == 1
                part(leg + (goes ? (steps ? 1 : -1) : 0), -2 + bob, 2, (steps ? 1 : 2) - bob, coat)
            }
        }
        if pose == .paw { part(8, frame % 4 < 2 ? -6 : -4, 3, 2, coat) }

        let head = sits ? 0 : bob
        if isCat {
            part(0, -10 + head, 2, 2, coat)
            part(6, -10 + head, 2, 2, coat)
        } else {
            part(0, -9 + head, 2, goes && isOdd ? 4 : 5, patch)
            part(6, -9 + head, 2, 2, patch)
            part(8, -6 + head, 2, 3, coat)
            part(9, -6 + head, 1, 1, dark)
            part(-1, -8 + head, 1, 6, 0xE8453C)
        }
        let blinks = lies || frame % 28 == 0
        for eye in [2, 6] { part(eye, (blinks ? -5 : -6) + head, 1, blinks ? 1 : 2, dark) }

        guard !lies, let hat else { return }
        func wear(_ left: Int, _ top: Int, _ w: Int, _ h: Int, _ color: UInt32) { part(left, top + head, w, h, color) }
        switch hat {
        case .party:
            wear(3, -10, 3, 2, isCat ? 0xFF4F9A : 0x46C8FF)
            wear(4, -12, 1, 2, 0xFFE066)
        case .flower:
            wear(3, -10, 3, 2, pink)
            wear(4, -10, 1, 1, 0xFFE066)
        case .glasses:
            wear(1, -6, 8, 1, 0x5F66D6)
            wear(2, -6, 2, 2, 0x2B2F77)
            wear(6, -6, 2, 2, 0x2B2F77)
        case .straw:
            wear(-1, -9, 11, 1, 0xE9C46A)
            wear(2, -11, 5, 2, 0xE9C46A)
            wear(2, -10, 5, 1, 0xE8453C)
        case .coat:
            wear(-8, -8, 9, 4, isCat ? 0xFFD23F : 0x4FB6FF)
            wear(0, -9, 8, 2, isCat ? 0xFFD23F : 0x4FB6FF)
        case .witch:
            wear(0, -9, 9, 1, 0x8D5BD6)
            wear(2, -10, 5, 1, 0xFF9A2E)
            wear(2, -12, 3, 2, 0x6D3FB8)
        case .santa:
            wear(1, -9, 7, 1, white)
            wear(2, -11, 5, 2, red)
            wear(0, -11, 2, 2, white)
            wear(-2, -8, 2, 6, isCat ? 0x39B36B : red)
        }
    }

    // MARK: - The twelve months

    /// What is there all the time, behind the two.
    private func drawBack(_ month: Int, _ t: Double) {
        let ground = Double(ground), wide = Double(width), high = Double(Self.height)
        switch month {
        case 1: fall(t, 14, 7, [0xFFE066, 0xFF4F9A, 0x46C8FF, 0x7BE08A], 2)
        case 2: fall(t, 16, 6, [0xFFB3CD, 0xFF86AD], 5, 2)
        case 3:
            ball(Double(kennel - 12), 7, 3, 0xFFD23F)
            for i in 0..<8 {
                let angle = Double(i) * 0.785 + Double(step(t * 3)) * 0.39
                box(Double(kennel - 12) + cos(angle) * 6, 7 + sin(angle) * 6, 1, 1, 0xFFB02E)
            }
            floor(0xE8C07A)
        case 4: fall(t, 8, 16, [0x8FE3FF], 0, 1, 2)
        case 5: floor(0x5AA552)
        case 6:
            for i in 0..<amount(30) {
                let x = rest(chance(i + 50) * wide - rest(t * 7, wide) + wide, wide)
                box(x, rest(chance(i) * 40 + t * 46, high + 6) - 4, 1, 3, 0x6FB4DC)
            }
        case 7: fall(t, 16, 40, [0x6FB4DC], 0, 1, 2)
        case 8:
            for (i, color) in ([0xFF5D5D, 0xFFB02E, 0xFFE066, 0x6FDC7A, 0x5AB4FF] as [UInt32]).enumerated() {
                let radius = Double(60 - i)
                for part in 0..<120 {
                    let y = ground + 44 - sin(Double(part) * 0.0262) * radius
                    if y >= 0 && y < ground { box(middle + cos(Double(part) * 0.0262) * radius * 1.25, y, 2, 1, color) }
                }
            }
            floor(grass)
        case 9:
            floor(grass)
            let petals: [UInt32] = [0xFF86AD, 0xFFE066, 0xB98CFF]
            for place in stride(from: 5, to: width, by: 17) {
                let (x, sway) = (Double(place), Double(step(t * 2 + Double(place)) % 2))
                box(x, ground - 4, 1, 4, grass)
                box(x - 1 + sway, ground - 5, 3, 1, petals[place % 3])
                box(x + sway, ground - 6, 1, 3, petals[place % 3])
            }
        case 10:
            for i in 0..<Int((wide / 90).rounded(.up)) {
                let x = rest(Double(i * 90) + t * 13, wide + 16) - 8
                let (y, wing) = (3 + sin(t * 3 + Double(i)) * 2, step(t * 6) % 2 == 1 ? -1.0 : 1)
                box(x - 1, y, 3, 2, 0x9A7BD0)
                box(x - 5, y + wing, 4, 1, 0x9A7BD0)
                box(x + 2, y + wing, 4, 1, 0x9A7BD0)
            }
        case 11:
            for i in 0..<amount(6) {
                let x = rest(Double(i * 31 + 12) + sin(t + Double(i)) * 3, wide)
                let y = high - rest(chance(i) * 40 + t * 3, high + 8)
                box(x, y, 4, 4, 0xFFB347)
                box(x + 1, y + 1, 2, 2, 0xFFF0B0)
                box(x + 1, y + 4, 2, 1, 0xE0702A)
            }
            floor(0x2F6EA8, y: self.ground - 1, height: 2)
            for x in stride(from: 0, to: width, by: 9) { box(Double(x + step(t * 3) % 9), ground - 1, 3, 1, 0x7FC0EE) }
        default:
            fall(t, 30, 6, [white, 0xCFE6FF], 3)
            floor(0xEAF4FF)
        }
    }

    /// t in seconds, part how much of it is over.
    private func drawScene(_ month: Int, _ t: Double, _ part: Double) {
        let c = middle, ground = Double(ground)
        switch month {
        case 1: // Fireworks
            let sparks: [UInt32] = [0xFFE066, pink, 0x6FD8FF]
            for i in 0..<3 {
                let since = t + Double(i) * 0.9
                let (age, round, x) = (rest(since, 2.7), step(since / 2.7), c + Double(i - 1) * 14)
                if age < 0.7 {
                    box(x, ground - age * 22, 1, 3, white)
                } else if age < 1.7 {
                    for spark in 0..<10 {
                        let (angle, far) = (Double(spark) * 0.628, (age - 0.7) * 11)
                        box(x + cos(angle) * far, 8 + sin(angle) * far * 0.7, 1, 1, spark % 2 == 1 ? sparks[(i + round) % 3] : white)
                    }
                }
            }
            cat(c - 34, 1, .stand, up: hop(t))
            dog(c + 34, -1, .stand, up: hop(t + 0.5))
        case 2: // Side by side, with hearts
            let near = min(1, t / 1.5)
            cat(c - 34 + near * 21, 1, near < 1 ? .walk : .sit)
            dog(c + 34 - near * 20, -1, near < 1 ? .walk : .sit)
            guard near == 1 else { return }
            for i in 0..<3 {
                let rise = rest(t * 0.6 + Double(i) / 3, 1)
                picture(c - 1 + sin(rise * 6 + Double(i)) * 5, ground - 11 - rise * 7, ["x.x", "xxx", ".x."], ["x": i % 2 == 1 ? 0xFF9FC0 : 0xFF4F7B])
            }
        case 3: // A beach ball
            let turn = rest(t, 2)
            let along = turn < 1 ? turn : 2 - turn
            let (x, y) = (c - 24 + along * 48, ground - 6 - sin(along * 3.14) * 7)
            cat(c - 36, 1, .stand, up: along < 0.12 ? 3 : 0)
            dog(c + 36, -1, .stand, up: along > 0.88 ? 3 : 0)
            ball(x, y, 2, white)
            box(x - 1, y - 2, 1, 5, 0xFF4F5E)
            box(x + 1, y - 1, 1, 3, 0x46A8FF)
        case 4: // Songkran
            let isCats = step(t / 2) % 2 == 0
            let (side, since) = (isCats ? 1.0 : -1, rest(t, 2))
            cat(c - 30, 1, .stand, up: isCats ? 0 : hop(t, speed: 12))
            dog(c + 30, -1, .stand, up: isCats ? hop(t, speed: 12) : 0)
            for isLeft in [true, false] {
                let (x, y) = (isLeft ? c - 17 : c + 17, ground - 5)
                box(isLeft ? x - 2 : x - 4, y, 6, 2, isLeft ? 0xFF5D8F : 0x7BE04F)
                box(x - 1, y - 2, 3, 2, 0xFFE066)
                box(isLeft ? x - 1 : x, y + 2, 2, 2, 0xFFB02E)
            }
            for i in 0..<9 where since > 0.2 {
                let along = rest(since * 1.6 + Double(i) / 9, 1)
                box(c - side * 12 + side * along * 32, ground - 5 - sin(along * 3.1) * 4, 2, 1, i % 2 == 1 ? 0x8FE3FF : 0xDFF7FF)
            }
            for i in 0..<6 where since > 0.5 {
                let drop = i + step(t * 8)
                box(c + side * 26 + chance(drop) * 12 - 6, ground - chance(drop + 7) * 12, 1, 2, 0xBFF0FF)
            }
        case 5: // One ice cream
            let eaten = step(part * 7)
            cat(c - 15, 1, step(t * 2) % 2 == 1 ? .paw : .sit)
            dog(c + 16, -1, step(t * 2 + 1) % 2 == 1 ? .paw : .sit)
            for row in 0..<5 {
                box(c - 2 + Double(row / 2), ground - 5 + Double(row), 5 - row / 2 * 2, 1, row % 2 == 1 ? 0xD99A52 : 0xF0BD78)
            }
            if eaten < 6 { ball(c, ground - 7, eaten > 3 ? 1 : 2, 0xFFB3D1, 0xFF8FBB) }
            if eaten < 4 { ball(c, ground - 10, eaten > 1 ? 1 : 2, 0xFFF1C9, 0xFFE19A) }
            if eaten < 2 { box(c, ground - 14, 2, 2, red) }
            if eaten < 6 { box(c + 3, ground - 6 + rest(t, 1.2) * 5, 1, 1, 0xFF8FBB) }
        case 6: // Under one umbrella
            let (x, way) = (c + sin(t * 0.78) * 16, cos(t * 0.78) > 0 ? 1 : -1)
            box(x - 20, 5, 42, self.ground - 5, 0)
            cat(x - Double(10 * way), way, .walk)
            dog(x + Double(11 * way), way, .walk)
            box(x, 3, 1, self.ground - 7, 0xE9D6B8)
            for (row, cloth) in [(-7.0, 14), (-14, 28), (-20, 41)].enumerated() {
                box(x + cloth.0, Double(1 + row), cloth.1, 1, 0xFF4F5E)
                box(x - 4, Double(1 + row), 8, 1, 0xFFD9DC)
            }
            for i in 0..<5 { box(x - 20 + Double(i * 10), 1 - rest(t * 3 + Double(i) * 0.7, 1) * 2, 1, 1, 0xBFE6FF) }
        case 7: // A puddle and a paper boat
            box(c - 22, ground - 1, 45, 2, 0x3B8FC4)
            box(c - 16, ground - 1, 9, 1, 0xA7DCFF)
            picture(c + sin(t) * 5 - 3, ground - 5 + Double(step(t * 3) % 2), ["...w...", "..www..", "wwwwwww", ".ggggg."], ["w": white, "g": 0xCFD8E6])
            for isCat in [true, false] {
                let (x, since) = (isCat ? c - 24 : c + 24, rest(t + (isCat ? 0 : 1), 2))
                pet(isCat, x, isCat ? 1 : -1, .stand, since < 1 ? sin(since * 3.14) * 5 : 0)
                guard since > 1 && since < 1.5 else { continue }
                for i in 0..<8 {
                    box(x + (Double(i) - 3.5) * (since - 1) * 12, ground - sin((since - 1) * 6.2) * Double(4 + i % 3 * 2), 1, 2, 0x8FD8FF)
                }
            }
        case 8: // A frog
            let leap = min(1, rest(t, 1.6) / 0.7)
            let side = step(t / 1.6) % 2 == 1 ? -1.0 : 1
            let up = sin(leap * 3.14) * 8
            picture(c - side * 8 + side * 16 * leap - 2, ground - 4 - up, ["wk.wk", "ggggg", "grrrg", "g...g"],
                    ["g": 0x6FDC5A, "k": 0x111111, "w": white, "r": 0xD6FFB8])
            cat(c - 30, 1, .paw)
            dog(c + 30, -1, up > 4 ? .stand : .sit, up: up > 4 ? 2 : 0)
        case 9: // After a butterfly
            let (x, y, way) = (c + sin(t * 1.3) * 30, 4 + sin(t * 4) * 2, cos(t * 1.3) > 0 ? 1 : -1)
            let isWide = step(t * 8) % 2 == 1
            cat(x - Double(20 * way), way, .run, up: hop(t, speed: 4, height: 5))
            dog(x - Double(46 * way), way, .run, up: hop(t + 1, speed: 4))
            box(x, y, 1, 4, white)
            let wing = isWide ? 3 : 1
            for left in [x - Double(wing), x + 1] {
                box(left, y - 1, wing, 3, 0x7FD0FF)
                box(isWide && left < x ? left + 1 : left, y + 2, isWide ? 2 : 1, 2, 0xFF9AD0)
            }
        case 10: // A pumpkin that jumps
            let since = rest(t, 3)
            let up = since > 1.5 && since < 2.2 ? sin((since - 1.5) * 4.5) * 4 : 0
            let glow: UInt32 = step(t * 6) % 3 != 0 ? 0xFFE066 : 0xFFB02E
            let y = ground - 8 - up
            box(c - 5, y + 1, 11, 6, orange)
            box(c - 4, y, 9, 8, orange)
            box(c - 2, y, 1, 8, 0xD9660C)
            box(c + 2, y, 1, 8, 0xD9660C)
            box(c, y - 2, 1, 2, 0x5AA552)
            box(c - 3, y + 2, 2, 2, glow)
            box(c + 2, y + 2, 2, 2, glow)
            box(c - 3, y + 5, 7, 1, glow)
            cat(c - 24, 1, .paw)
            dog(c + 25 + up, -1, up != 0 ? .run : .sit, up: up * 0.6)
        case 11: // Loy Krathong
            cat(c - 32, 1, t < 2 ? .paw : .sit, up: 2)
            dog(c + 33, -1, .sit, up: 2)
            picture(part * Double(width + 10) - 10, ground - 6 - Double(step(t * 2) % 2),
                    ["....y....", "....w....", ".p.pwp.p.", "pppppppppp", "ggggggggg", ".ggggggg."],
                    ["y": 0xFFE066, "w": white, "p": 0xFF86C0, "g": 0x4FAE4A])
        default: // A snowman
            let snow: UInt32 = 0xF4F9FF, shade: UInt32 = 0xBCD6F2
            // Rolled, stacked and dressed for more than half of the time, then danced around
            let (low, belly, top) = (min(1, part / 0.24), min(1, (part - 0.24) / 0.18), min(1, (part - 0.42) / 0.12))
            let isDone = part > 0.62
            ball(c - (1 - low) * 12, ground - 3 + (1 - low) * 2, round(1 + low * 2), snow, shade)
            if belly > 0 { ball(c, ground - 8 - (1 - belly) * 4, round(1 + belly), snow, shade) }
            if top > 0 { ball(c, ground - 12 - (1 - top) * 3, 1, snow) }
            if part > 0.55 {
                box(c - 1, ground - 12, 1, 1, 0x111111)
                box(c + 1, ground - 12, 1, 1, 0x111111)
                box(c + 2, ground - 11, 2, 1, orange)
                box(c - 2, ground - 10, 5, 1, red)
                box(c, ground - 7, 1, 1, 0x334455)
                box(c, ground - 4, 1, 1, 0x334455)
            }
            if isDone {
                box(c - 2, ground - 14, 5, 1, slate)
                box(c - 1, ground - 16, 3, 2, slate)
                box(c - 6, ground - 9, 4, 1, wood)
                box(c + 3, ground - 9, 4, 1, wood)
            }
            cat(c - 22 - (1 - low) * 12, 1, isDone ? .stand : low < 1 ? .walk : .paw, up: isDone ? hop(t) : 0)
            dog(c + 23, -1, isDone ? .stand : .paw, up: isDone ? hop(t + 0.6) : 0)
        }
    }

    // MARK: - The seven games

    private func drawGame(_ game: Int, _ t: Double) {
        let c = middle, ground = Double(ground)
        switch game {
        case 0: // Tag
            let (x, way) = (c + sin(t * 1.57) * 44, cos(t * 1.57) > 0 ? 1 : -1)
            cat(x + Double(14 * way), way, .run)
            dog(x - Double(16 * way), way, .run)
        case 1: // Leapfrog
            let (part, side) = (rest(t, 2) / 2, step(t / 2) % 2 == 1 ? -1 : 1)
            let jumps = part > 0.2 && part < 0.8
            dog(c, 1, .sleep)
            cat(c - Double(side * 28) + Double(side * 56) * part, side, jumps ? .run : .walk, up: jumps ? sin((part - 0.2) * 5.2) * 8 : 0)
        case 2: // A nap
            dog(c + 11, -1, .sleep)
            cat(c - 11, 1, .sleep)
            for i in 0..<2 {
                let rise = rest(t * 0.5 + Double(i) / 2, 1)
                picture(c + 3 + rise * 8, ground - 8 - rise * 9, ["xxxx", "..x.", ".x..", "xxxx"], ["x": 0xA9C8FF])
            }
        case 3: // A ball of yarn
            let (swing, odd) = (sin(t * 1.57), Double(step(t * 8) % 2))
            let x = c + swing * 18
            box(c - 24, ground, round(x - c + 24), 1, pink)
            cat(c - 34, 1, swing < -0.6 ? .paw : .sit)
            dog(c + 34, -1, swing > 0.6 ? .paw : .sit)
            ball(x, ground - 2, 2, pink)
            box(x - 1, ground - 3 + odd, 3, 1, 0xFFB3D6)
            box(x - 1 + odd, ground - 4, 1, 3, 0xFFB3D6)
        case 4: // A dance
            let (sway, way) = (step(t * 2) % 2 == 1 ? 2.0 : -2, step(t) % 2 == 1 ? 1 : -1)
            cat(c - 14 + sway, way, .stand, up: hop(t, speed: 6.28, height: 2))
            dog(c + 14 - sway, -way, .stand, up: hop(t + 0.5, speed: 6.28, height: 2))
            for (i, color) in ([pink, 0xFFD23F, 0x6FD8FF, 0x8BE07A] as [UInt32]).enumerated() {
                let rise = rest(t * 0.5 + Double(i) / 4, 1)
                picture(c - 38 + Double(i * 24) + sin(rise * 6) * 2, ground - 10 - rise * 8, [".xx", ".x.", ".x.", "xx."], ["x": color])
            }
        case 5: // A ride
            let (x, way) = (c + sin(t * 0.785) * 36, cos(t * 0.785) > 0 ? 1 : -1)
            dog(x, way, .walk)
            cat(x - Double(6 * way), -way, .sleep, up: Double(8 + step(t * 8) % 2))
        default: // After its own tail
            let (way, watches) = (step(t * 5) % 2 == 1 ? 1 : -1, rest(t, 4) <= 2.6)
            dog(c + 18 + Double(way), way, .run, up: hop(t, speed: 8, height: 2))
            cat(c - 22, 1, watches ? .sit : .stand, up: watches ? 0 : hop(t, speed: 9, height: 4))
        }
    }
}
