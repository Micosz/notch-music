//
//  Motion.swift
//  boringNotch
//
//  The movements shared by the whole notch, so everything feels like one piece.
//  All of them settle for a plain fade when macOS is set to reduce motion.
//

import SwiftUI

enum Motion {
    /// Small things: buttons, icons, knobs.
    static let pop = Animation.spring(response: 0.34, dampingFraction: 0.58)
    /// Large things: pages, highlights, titles.
    static let glide = Animation.spring(response: 0.45, dampingFraction: 0.78)
    /// Opening the notch: smooth, critically-damped glide with no bounce.
    static let notchOpen = Animation.spring(response: 0.34, dampingFraction: 1.0)
    /// Closing the notch: crisp, smooth tuck-in with no bounce.
    static let notchClose = Animation.spring(response: 0.28, dampingFraction: 1.0)
    /// Hover anticipation on the closed notch before it opens.
    static let notchHover = Animation.spring(response: 0.24, dampingFraction: 1.0)
}

// MARK: - Coming and going

private struct Blurred: ViewModifier {
    var offset = CGSize.zero
    var scale: CGFloat = 1
    var blur: CGFloat = 12
    var isAway = false
    var anchor = UnitPoint.center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = isAway && !reduceMotion
        content
            .scaleEffect(moves ? scale : 1, anchor: anchor)
            .offset(moves ? offset : .zero)
            .blur(radius: moves ? blur : 0)
            .opacity(isAway ? 0 : 1)
    }
}

extension AnyTransition {
    /// Slides in out of a blur. Negative comes from the left.
    static func drift(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition {
        .modifier(active: Blurred(offset: CGSize(width: x, height: y), isAway: true), identity: Blurred())
    }

    /// Grows out of a blur.
    static func bloom(anchor: UnitPoint = .center) -> AnyTransition {
        .modifier(active: Blurred(scale: 0.8, isAway: true, anchor: anchor), identity: Blurred(anchor: anchor))
    }

    /// Asymmetric open/close reveal for the notch body: smooth fade-in on open, quick tuck-away on close.
    static var notchContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: Blurred(offset: CGSize(width: 0, height: -4), scale: 0.96, blur: 6, isAway: true, anchor: .top),
                identity: Blurred(anchor: .top)
            ).animation(.easeOut(duration: 0.24)),
            removal: .modifier(
                active: Blurred(offset: CGSize(width: 0, height: -4), scale: 0.96, blur: 4, isAway: true, anchor: .top),
                identity: Blurred(anchor: .top)
            ).animation(.easeIn(duration: 0.14))
        )
    }
}

private struct Arrive: ViewModifier {
    let order: Int
    @State private var isAway: Bool

    init(order: Int, isEnabled: Bool) {
        self.order = order
        _isAway = State(initialValue: isEnabled)
    }

    func body(content: Content) -> some View {
        content
            .modifier(Blurred(offset: CGSize(width: 0, height: 12), scale: 0.9, isAway: isAway))
            .onAppear {
                // Rows further down are only met by scrolling, and must not keep the reader waiting
                let delay = order < 10 ? Double(order) * 0.04 : 0
                withAnimation(.spring(response: 0.5, dampingFraction: 0.72).delay(delay)) { isAway = false }
            }
    }
}

extension View {
    /// Rises into place when it appears, one after another by `order`.
    func arrives(_ order: Int = 0, isEnabled: Bool = true) -> some View {
        modifier(Arrive(order: order, isEnabled: isEnabled))
    }

    /// Rows and cards sink back at the edges of their scroll view.
    func sinksAtScrollEdges() -> some View {
        scrollTransition { content, phase in
            content
                .scaleEffect(phase.isIdentity ? 1 : 0.92)
                .opacity(phase.isIdentity ? 1 : 0.35)
                .blur(radius: phase.isIdentity ? 0 : 2)
        }
    }
}

// MARK: - Touch

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .animation(Motion.pop, value: configuration.isPressed)
    }
}

/// Leans towards the pointer, with a light following it.
private struct Tilt: ViewModifier {
    let cornerRadius: CGFloat
    @State private var size = CGSize(width: 1, height: 1)
    @State private var pointer: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let x = pointer.map { min(max($0.x / size.width, 0), 1) } ?? 0.5
        let y = pointer.map { min(max($0.y / size.height, 0), 1) } ?? 0.5
        let isLeaning = pointer != nil && !reduceMotion
        content
            .overlay {
                RadialGradient(
                    colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: x, y: y),
                    startRadius: 0, endRadius: max(size.width, 1) * 0.8
                )
                .blendMode(.plusLighter)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .opacity(isLeaning ? 1 : 0)
                .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(isLeaning ? (0.5 - y) * 22 : 0), axis: (1, 0, 0), perspective: 0.6)
            .rotation3DEffect(.degrees(isLeaning ? (x - 0.5) * 22 : 0), axis: (0, 1, 0), perspective: 0.6)
            .scaleEffect(isLeaning ? 1.04 : 1)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover { phase in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    if case .active(let location) = phase { pointer = location } else { pointer = nil }
                }
            }
    }
}

/// Turns in like a page when the value changes, such as the cover of the next song.
private struct Swing<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: value) { view, progress in
            let away = reduceMotion ? 0 : 1 - progress
            view
                .rotation3DEffect(.degrees(away * -80), axis: (0, 1, 0), perspective: 0.5)
                .scaleEffect(1 - abs(away) * 0.15)
                .blur(radius: abs(away) * 8)
        } keyframes: { _ in
            MoveKeyframe(0.0)
            SpringKeyframe(1.0, duration: 0.8, spring: Spring(response: 0.5, dampingRatio: 0.6))
        }
    }
}

extension View {
    func tilts(cornerRadius: CGFloat) -> some View { modifier(Tilt(cornerRadius: cornerRadius)) }
    func swings(on value: some Equatable) -> some View { modifier(Swing(value: value)) }
}

// MARK: - Light

extension NSColor {
    /// An average cover color is muddy. This keeps its hue and brings the color back.
    var vivid: NSColor {
        guard let color = usingColorSpace(.deviceRGB) else { return self }
        return NSColor(
            hue: color.hueComponent, saturation: min(color.saturationComponent * 2.5, 0.9),
            brightness: max(color.brightnessComponent, 0.8), alpha: 1)
    }
}

/// A light that runs along the lower edge once, as the notch opens.
/// Always in place, like the aurora: a view added while the notch grows would not follow its bounce.
struct EdgeLight: View {
    let shape: NotchShape
    let color: Color
    let isOpen: Bool
    @State private var position: CGFloat = -0.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            ZStack {
                shape.stroke(color, lineWidth: 5).blur(radius: 5)
                shape.stroke(.white, lineWidth: 1.5)
            }
            .mask {
                GeometryReader { geometry in
                    LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geometry.size.width * 0.6)
                        .offset(x: position * geometry.size.width)
                }
            }
            // The top belongs to the camera
            .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .center))
            .allowsHitTesting(false)
            .opacity(isOpen ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: isOpen)
            .onChange(of: isOpen) {
                position = -0.6
                if isOpen { withAnimation(.easeOut(duration: 0.78).delay(0.06)) { position = 1.05 } }
            }
        }
    }
}

extension NSImage {
    /// The three strongest hues of a cover, strongest first. Repeats when there are fewer, white when there are none.
    var vividColors: [Color] {
        let side = 24
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return [.white, .white, .white] }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var weights = [Double](repeating: 0, count: 12)
        for x in 0..<side {
            for y in 0..<side {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                // Colorful and bright pixels count most, gray ones hardly at all
                weights[Int(color.hueComponent * 12) % 12] += pow(color.saturationComponent, 2) * color.brightnessComponent
            }
        }
        let total = weights.reduce(0, +)
        guard total > Double(side * side) * 0.005 else { return [.white, .white, .white] }
        let hues = weights.indices.sorted { weights[$0] > weights[$1] }.filter { weights[$0] > total * 0.08 }
        return (0..<3).map { Color(hue: (Double(hues[$0 % hues.count]) + 0.5) / 12, saturation: 0.75, brightness: 1) }
    }
}

/// The cover's colors, drifting slowly behind the open notch while a song plays.
struct Aurora: View {
    let cover: NSImage
    let isShown: Bool
    @State private var colors: [Color] = [.white, .white, .white]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AuroraLayers(colors: colors, isMoving: isShown && !reduceMotion)
            // Only the fade: its size must follow the notch, not this slower animation
            .animation(.easeInOut(duration: isShown ? 0.8 : 0.2)) { $0.opacity(isShown ? 1 : 0) }
            .onChange(of: cover, initial: true) { colors = cover.vividColors }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Core Animation moves these by itself. Drawn by SwiftUI, every frame would redraw the whole notch.
private struct AuroraLayers: NSViewRepresentable {
    let colors: [Color]
    let isMoving: Bool

    func makeNSView(context: Context) -> LayersView { LayersView() }

    func updateNSView(_ view: LayersView, context: Context) {
        for (blob, color) in zip(view.blobs, colors) {
            blob.colors = [0.42, 0.12, 0].map { NSColor(color).withAlphaComponent($0).cgColor }
        }
        view.isMoving = isMoving
    }

    final class LayersView: NSView {
        let blobs = (0..<3).map { _ in CAGradientLayer() }
        private let shade = CAGradientLayer()

        var isMoving = false {
            didSet {
                guard isMoving != oldValue else { return }
                if isMoving {
                    for (index, blob) in blobs.enumerated() where blob.animationKeys()?.contains("drift") != true {
                        blob.add(Self.drift(index), forKey: "drift")
                    }
                }
                for blob in blobs { isMoving ? Self.resume(blob) : Self.pause(blob) }
            }
        }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for (index, blob) in blobs.enumerated() {
                blob.type = .radial
                (blob.startPoint, blob.endPoint) = Self.points(index, at: 0)
                layer?.addSublayer(blob)
            }
            // Black at the top, where the notch meets the camera
            shade.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
            shade.startPoint = CGPoint(x: 0.5, y: 1)
            shade.endPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(shade)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for sublayer in blobs + [shade] { sublayer.frame = bounds }
            CATransaction.commit()
        }

        /// Center and edge of one light, as parts of the view, `turn` from 0 to 1 through its loop.
        private static func points(_ index: Int, at turn: Double) -> (CGPoint, CGPoint) {
            let phase = Double(index) * 2.1
            let angle = turn * 2 * .pi
            let center = CGPoint(x: 0.5 + 0.42 * sin(angle + phase), y: 0.05 - 0.22 * cos(angle * 2 + phase))
            let radius = 0.34 + 0.05 * sin(angle + phase)
            return (center, CGPoint(x: center.x + radius, y: center.y + radius * 2.6))
        }

        private static func drift(_ index: Int) -> CAAnimation {
            let steps = (0...48).map { points(index, at: Double($0) / 48) }
            let group = CAAnimationGroup()
            group.animations = [("startPoint", steps.map(\.0)), ("endPoint", steps.map(\.1))].map { key, values in
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.values = values.map { NSValue(point: $0) }
                return animation
            }
            group.duration = 20 - Double(index) * 3
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            return group
        }

        private static func pause(_ layer: CALayer) {
            let time = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = time
        }

        private static func resume(_ layer: CALayer) {
            guard layer.speed == 0 else { return }
            let time = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - time
        }
    }
}

/// Bars rising in a wave while something loads.
struct WaveLoader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<5) { index in
                    let height = (sin(time * 6 - Double(index) * 0.7) + 1) / 2
                    Capsule()
                        .fill(.white.opacity(0.35 + 0.55 * height))
                        .frame(width: 4, height: 6 + 16 * height)
                }
            }
            .frame(height: 24)
        }
        .accessibilityLabel("กำลังโหลด")
    }
}

/// Dashes that start walking around the box while a file is held over it.
struct DropBorder: View {
    let cornerRadius: CGFloat
    let isTargeted: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isTargeted)) { context in
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(
                    isTargeted ? Color.accentColor.opacity(0.9) : Color.white.opacity(0.1),
                    style: StrokeStyle(
                        lineWidth: 3, lineCap: .round, dash: [10],
                        dashPhase: isTargeted ? -context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 20) * 30 : 0))
        }
        .shadow(color: isTargeted ? Color.accentColor.opacity(0.6) : .clear, radius: 8)
    }
}
