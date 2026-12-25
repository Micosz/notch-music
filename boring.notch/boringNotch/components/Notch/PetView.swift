import SwiftUI

/// The strip where the cat and the dog play. What they do follows the date, so there is nothing to set.
struct PetView: View {
    /// How large each drawn pixel is, in whole points so that it stays sharp.
    let pixelSize: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painter = PetPainter()

    var body: some View {
        GeometryReader { geometry in
            let width = Int(geometry.size.width) / pixelSize
            // Few frames: it is how such figures move, and each one costs the processor
            TimelineView(.animation(minimumInterval: 1 / 12, paused: reduceMotion)) { context in
                if let image = painter.image(width: width, at: context.date, isStill: reduceMotion) {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: CGFloat(width * pixelSize), height: CGFloat(PetScene.height * pixelSize))
                }
            }
        }
        .frame(height: CGFloat(PetScene.height * pixelSize))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private final class PetPainter {
    /// The system's own calendar may count other months.
    private let calendar = Calendar(identifier: .gregorian)
    private var scene: PetScene?

    func image(width: Int, at date: Date, isStill: Bool) -> CGImage? {
        guard width >= 100 else { return nil } // Not laid out yet
        if scene?.width != width { scene = PetScene(width: width) }
        guard let scene else { return nil }
        let day = (Int(date.timeIntervalSince1970) + calendar.timeZone.secondsFromGMT(for: date)) / 86400
        let seconds = date.timeIntervalSince(calendar.startOfDay(for: date))
        let month = calendar.component(.month, from: date)
        if isStill { scene.drawStill(day: day, month: month) } else { scene.draw(at: seconds, day: day, month: month) }
        guard let data = CGDataProvider(data: scene.pixels.withUnsafeBytes { Data($0) } as CFData) else { return nil }
        return CGImage(
            width: width, height: PetScene.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),
            provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
