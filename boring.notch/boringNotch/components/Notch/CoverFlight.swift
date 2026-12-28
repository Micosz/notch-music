//
//  CoverFlight.swift
//  boringNotch
//

import Defaults
import SwiftUI

/// Takes the cover from the closed notch to Home and back.
@Observable @MainActor
final class CoverFlight {
    nonisolated static let space = "notchWindow"

    /// Where Home's own cover is. Followed as the notch grows, and kept for the way back.
    var landing: CGRect?
    /// Until it has landed, and while the notch is closed, the flying cover is shown in place of Home's.
    private(set) var isFlying = true
    @ObservationIgnored private var landingTask: Task<Void, Never>?

    func opened(flies: Bool) {
        landingTask?.cancel()
        guard flies else { isFlying = false; return }
        landingTask = Task {
            // The notch has stopped bouncing by then
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { isFlying = false }
        }
    }

    func closed() {
        landingTask?.cancel()
        isFlying = true
    }
}

extension NSImage {
    /// Width by height of the frame a cover gets, from an upright video's to a wide one's. Anything beyond is cut.
    var coverShape: CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        let shape = size.width / size.height
        return abs(shape - 1) < 0.06 ? 1 : min(max(shape, 9 / 16), 16 / 9)
    }
}

/// The closed notch's cover, which grows into Home's place as the notch opens.
struct FlyingCover: View {
    let flight: CoverFlight
    let side: CGFloat
    /// From the middle of the notch.
    let x: CGFloat
    /// In Home's place, or on the way there.
    let isAway: Bool
    let isShown: Bool
    @ObservedObject private var musicManager = MusicManager.shared

    var body: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            // Cut to the closed notch's square, and more of a video's cover shows as the frame gets wider
            .aspectRatio(contentMode: .fill)
            .overlay {
                // As dim as Home's cover while paused
                Rectangle().fill(.black).scaleEffect(1 / 0.85).blur(radius: 50)
                    .opacity(isAway && !musicManager.isPlaying ? 0.8 : 0)
            }
            .modifier(Flight(
                progress: isAway ? 1 : 0,
                start: CGRect(x: x - side / 2, y: 6, width: side, height: side),
                end: flight.landing.map { $0.offsetBy(dx: -windowSize.width / 2, dy: 0) }))
            .swings(on: musicManager.albumArt)
            .opacity(isShown ? 1 : 0)
            // Landing swaps two equal pictures, which must not fade
            .opacity(flight.isFlying ? 1 : 0)
            .animation(nil, value: flight.isFlying)
    }
}

/// Moves by its own progress, so the end may move too without breaking the animation.
private struct Flight: ViewModifier, Animatable {
    var progress: CGFloat
    let start: CGRect
    let end: CGRect?

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let end = end ?? start
        let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * progress }
        let radius = MusicPlayerImageSizes.cornerRadiusInset
        content
            .frame(width: max(0, mix(start.width, end.width)), height: max(0, mix(start.height, end.height)))
            .clipShape(RoundedRectangle(cornerRadius: max(0, mix(radius.closed, Defaults[.cornerRadiusScaling] ? radius.opened : radius.closed))))
            .offset(x: mix(start.midX, end.midX), y: mix(start.minY, end.minY))
    }
}
