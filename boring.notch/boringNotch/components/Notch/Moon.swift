//
//  Moon.swift
//  boringNotch
//
//  The moon of the logo. At startup its black pixels gather and become the notch, and in Home it fills up
//  while a song is on its way. Windows draws the same in Moon.cs; the checks compare the two.
//

import SwiftUI

enum Moon {
    // MARK: At startup

    /// From the first pixel to the last one in its place, in seconds.
    static let assembly = 2.45
    /// How far the crescent's middle is below the screen's edge.
    static let depth = 150.0
    private static let cell = 5.0

    /// The logo's crescent, in cells from its middle.
    static let crescent: [(x: Int, y: Int)] = (-10...10).flatMap { y in (-10...10).map { x in (x: x, y: y) } }
        .filter { $0.x * $0.x + $0.y * $0.y <= 104 && ($0.x - 5) * ($0.x - 5) + ($0.y + 3) * ($0.y + 3) > 62 }

    /// The black squares at a moment. They fly in, form the crescent, then fill a notch of this size.
    /// Measured from the middle of the notch's top. Only its lower corners are round.
    static func pixels(at time: Double, filling size: CGSize, corner: Double) -> [CGRect] {
        let columns = Int((size.width / cell).rounded(.up)), rows = Int((size.height / cell).rounded(.up))
        let places = (0..<max(0, columns * rows)).filter { i in
            let x = (Double(i % columns) + 0.5) * cell, y = (Double(i / columns) + 0.5) * cell
            return hypot(max(0, corner - min(x, size.width - x)), max(0, y - size.height + corner)) <= corner
        }
        return places.enumerated().compactMap { i, place in
            let late = random(i + 1700)
            let gathered = easeOut((time - late * 0.45) / 0.75)
            guard gathered > 0 else { return nil }
            let risen = smooth((time - 1.35 - random(i + 2500) * 0.5) / 0.55)
            // Every cell of the crescent gets a first square before any gets a second
            let part = crescent[i < crescent.count ? i * 7 % crescent.count : Int(random(i) * Double(crescent.count))]
            let start = random(i + 900) * 2 * .pi
            let angle = start + (1 - gathered) * 1.6, away = (150 + late * 170) * (1 - gathered)
            // Cut at the notch's edges, which rarely fall on whole cells
            let left = Double(place % columns) * cell, top = Double(place / columns) * cell
            let (width, height) = (min(cell, size.width - left), min(cell, size.height - top))
            let x = mix(cos(angle) * away * 1.5 + Double(part.x) * cell, left - size.width / 2, risen) + sin(risen * .pi) * (start - .pi) * 14
            let y = mix(depth + sin(angle) * away + Double(part.y) * cell, top, risen)
            let grown = min(1, gathered * 3)
            // A little over each other, or the wallpaper shines through the seams
            return CGRect(x: x, y: y, width: (mix(cell, width, risen) + 0.5) * grown, height: (mix(cell, height, risen) + 0.5) * grown)
        }
    }

    /// How bright it is around the crescent.
    static func glow(at time: Double) -> Double { smooth((time - 0.7) / 0.4) * (1 - smooth((time - 1.35) / 0.4)) * 0.55 }

    // MARK: Before a song

    /// The shortest time the moon is seen, for a player that answers at once.
    static let shortest = 0.5
    /// From the song's first sound to the moon seen from its edge, when the cover turns up in its place.
    static let setting = 0.62
    /// Cells from the middle to the edge.
    static let radius = 11

    enum Shade { case dark, light, crater }

    /// How full it is after waiting this long, never quite: from 0 for a new moon to 1 for a full one.
    static func phase(waited: Double, sinceFull: Double? = nil) -> Double {
        let filling = 0.1 + 0.72 * (1 - exp(-waited / 3.2))
        return sinceFull.map { mix(filling, 1, smooth($0 / 0.35)) } ?? filling
    }

    /// How wide it looks as it turns away once it is full.
    static func width(sinceFull: Double) -> Double { cos(min(1, max(0, (sinceFull - 0.4) / (setting - 0.4))) * .pi / 2) }

    /// Nil outside the moon.
    static func shade(x: Int, y: Int, phase: Double) -> Shade? {
        guard x * x + y * y <= 126 else { return nil }
        guard Double(x) > cos(.pi * phase) * Double(126 - y * y).squareRoot() - 0.01 else { return .dark }
        let isCrater = (x + 4) * (x + 4) + (y + 3) * (y + 3) < 7 || (x - 4) * (x - 4) + (y - 4) * (y - 4) < 5 || (x - 2) * (x - 2) + (y + 6) * (y + 6) < 3
        return isCrater ? .crater : .light
    }

    // MARK: Moving

    static func mix(_ from: Double, _ to: Double, _ part: Double) -> Double { from + (to - from) * part }
    static func smooth(_ value: Double) -> Double { let v = min(1, max(0, value)); return v * v * (3 - 2 * v) }
    private static func easeOut(_ value: Double) -> Double { 1 - pow(1 - min(1, max(0, value)), 3) }
    /// Always the same for the same number.
    private static func random(_ seed: Int) -> Double { let v = sin(Double(seed) * 127.1 + 3.7) * 43758.5; return v - v.rounded(.down) }
}

/// From pressing play until the song sounds.
struct SongWait: Equatable {
    let start = Date.now
    /// Whether the player itself has to be opened first.
    let opensPlayer: Bool
    /// When the moon starts to become full, as the song sounds.
    var fullAt: Date?
}

private let moonlight = Color(red: 1, green: 0.914, blue: 0.722)

/// The pixels that become the closed notch.
struct AssemblingNotch: View {
    /// Of the notch they become.
    let size: CGSize
    let corner: CGFloat
    let start: Date

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, canvas in
                let time = timeline.date.timeIntervalSince(start)
                context.translateBy(x: canvas.width / 2, y: 0)
                let middle = CGPoint(x: 0, y: Moon.depth), reach = 115.0
                context.opacity = Moon.glow(at: time)
                context.fill(
                    Path(CGRect(x: -reach, y: middle.y - reach, width: 2 * reach, height: 2 * reach)),
                    with: .radialGradient(Gradient(colors: [moonlight, moonlight.opacity(0)]), center: middle, startRadius: 20, endRadius: reach))
                context.opacity = 1
                context.fill(Path { path in path.addRects(Moon.pixels(at: time, filling: size, corner: corner)) }, with: .color(.black))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ShownOnceAssembled: ViewModifier {
    let isAssembling: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isAssembling ? 0 : 1)
            .animation(.easeOut(duration: 0.35).delay(0.3), value: isAssembling)
    }
}

/// Stands in Home while a song is on its way.
struct SongWaitView: View {
    let wait: SongWait
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let room: CGFloat = 24

    var body: some View {
        // Far enough for the stars
        HStack(spacing: 34) {
            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                Canvas { draw(in: $0, size: $1, at: timeline.date) }
            }
            // The stars and the light reach out beside the moon, which is as large as the cover after it
            .padding(-Self.room)
            .aspectRatio(1, contentMode: .fit)
            .padding(5)
            // A player that is already there answers too soon for words
            if wait.fullAt == nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text(wait.opensPlayer ? "กำลังเปิด YouTube Music" : "กำลังเริ่มเพลง").font(.headline).foregroundStyle(.white)
                    HStack(spacing: 7) {
                        ForEach(0..<3) { dot in
                            Circle().fill(moonlight).frame(width: 6, height: 6)
                                .phaseAnimator(reduceMotion ? [1] : [0.3, 1]) { view, opacity in view.opacity(opacity) } animation: { _ in
                                    .easeInOut(duration: 0.55).delay(Double(dot) * 0.15)
                                }
                        }
                    }
                }
                .modifier(Late(delay: Moon.shortest))
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.2), value: wait.fullAt)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func draw(in context: GraphicsContext, size: CGSize, at date: Date) {
        var context = context
        let waited = date.timeIntervalSince(wait.start), sinceFull = wait.fullAt.map { date.timeIntervalSince($0) }
        context.translateBy(x: size.width / 2, y: size.height / 2)
        let moon = min(size.width, size.height) - 2 * Self.room, cell = moon / 24.5

        if !reduceMotion {
            for star in 0..<9 {
                let angle = Double(star) * 0.7 + waited * 0.12, reach = moon * (0.57 + Double(star % 3) * 0.05)
                context.opacity = max(0, (0.35 + 0.65 * sin(waited * 2 + Double(star) * 2)) * min(1, waited * 2))
                context.fill(Path(CGRect(x: cos(angle) * reach, y: sin(angle) * reach * 0.94, width: 2.5, height: 2.5)), with: .color(moonlight))
            }
        }
        if let sinceFull, sinceFull > 0 {
            context.opacity = min(1, sinceFull * 4) * 0.6
            let reach = size.width / 2
            context.fill(
                Path(CGRect(x: -reach, y: -reach, width: 2 * reach, height: 2 * reach)),
                with: .radialGradient(Gradient(colors: [moonlight, moonlight.opacity(0)]), center: .zero, startRadius: moon / 4, endRadius: reach))
            if !reduceMotion { context.scaleBy(x: Moon.width(sinceFull: sinceFull), y: 1) }
        }
        context.opacity = 1
        let grown = reduceMotion ? 1 : 0.6 + 0.4 * Moon.smooth(waited / 0.35)
        context.scaleBy(x: grown, y: grown)
        let phase = Moon.phase(waited: waited, sinceFull: sinceFull.flatMap { $0 > 0 ? $0 : nil })
        // One path for each shade, so no seams show between its cells
        var paths: [Moon.Shade: Path] = [:]
        for y in -Moon.radius...Moon.radius {
            for x in -Moon.radius...Moon.radius {
                guard let shade = Moon.shade(x: x, y: y, phase: phase) else { continue }
                paths[shade, default: Path()].addRect(CGRect(x: (Double(x) - 0.5) * cell, y: (Double(y) - 0.5) * cell, width: cell, height: cell))
            }
        }
        for (shade, path) in paths {
            let color = switch shade {
            case .dark: Color(red: 0.11, green: 0.129, blue: 0.259)
            case .light: moonlight
            case .crater: Color(red: 0.941, green: 0.784, blue: 0.467)
            }
            context.fill(path, with: .color(color))
        }
    }
}

/// Appears a moment later than the views around it.
private struct Late: ViewModifier {
    let delay: Double
    @State private var isShown = false

    func body(content: Content) -> some View {
        content.opacity(isShown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.25).delay(delay)) { isShown = true } }
    }
}

/// Turns up from its edge as it appears, where the moon has just turned away.
struct TurnsUp: ViewModifier {
    @State private var angle: Double

    init(isEnabled: Bool) { _angle = State(initialValue: isEnabled ? -90 : 0) }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.5)
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { angle = 0 } }
    }
}
