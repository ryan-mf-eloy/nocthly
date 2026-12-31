import CoreGraphics
import NocthlyDesign

/// How the picture of a site is shown. Sites send photos, cards with the title written on them and logos made for a white
/// page, and all of them have to look right on black.
nonisolated enum LinkCover: Hashable, Sendable {
    /// Fills its place and is cut to it.
    case photo
    /// All of it, on the colour that it has at its edges: what is written on it is not cut.
    case card(NColorValue)
    /// A logo or an icon on no ground, with air around it. A dark one is turned light, and keeps its hue.
    case mark(isDark: Bool)
    /// Too small to fill anything: as large as it is, with air around it.
    case small

    var hasAir: Bool {
        switch self {
        case .photo, .card: false
        case .mark, .small: true
        }
    }

    /// Pixels. With less it is `small`.
    static let smallest = 96
    /// The side of the sample that is looked at.
    static let sample = 32

    @concurrent static func of(_ image: CGImage) async -> LinkCover {
        let side = sample
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .photo }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return .photo }
        let row = context.bytesPerRow
        let pixels = (0..<side * side).map { index in
            let place = data.advanced(by: index / side * row + index % side * 4)
            return Pixel((0..<4).map { Double(place.load(fromByteOffset: $0, as: UInt8.self)) / 255 })
        }
        return LinkCover(pixels, size: CGSize(width: image.width, height: image.height))
    }

    struct Pixel: Hashable, Sendable {
        var color: NColorValue
        var alpha: Double

        /// - Parameter channels: red, green and blue already multiplied by the last one, as they are drawn.
        init(_ channels: [Double]) {
            alpha = channels[3]
            color = alpha > 0 ? NColorValue(red: channels[0] / alpha, green: channels[1] / alpha, blue: channels[2] / alpha) : NColorValue(white: 0)
        }
    }

    /// - Parameters:
    ///   - pixels: of a sample of it, a square.
    ///   - size: what it had before.
    init(_ pixels: [Pixel], size: CGSize) {
        let side = Int(Double(pixels.count).squareRoot()), seen = pixels.filter { $0.alpha > 0.5 }
        let edge = pixels.indices.filter { $0 < side || $0 >= pixels.count - side || $0 % side == 0 || $0 % side == side - 1 }.map { pixels[$0] }
        if edge.contains(where: { $0.alpha < 0.9 }) {
            // An icon is a square without its corners, and has a ground of its own.
            let isIcon = Double(seen.count) > 0.7 * Double(pixels.count)
            let dark = seen.count { $0.color.luminance < 0.06 }
            self = .mark(isDark: !isIcon && Double(dark) > 0.4 * Double(seen.count))
        } else if min(size.width, size.height) < CGFloat(Self.smallest) {
            self = .small
        } else if let ground = Self.ground(edge.map(\.color)) {
            self = .card(ground)
        } else {
            self = .photo
        }
    }

    /// The colour that all of them have, but for what a JPEG does to it.
    private static func ground(_ colors: [NColorValue]) -> NColorValue? {
        func middle(_ channel: KeyPath<NColorValue, Double>) -> Double { colors.map { $0[keyPath: channel] }.sorted()[colors.count / 2] }
        guard !colors.isEmpty else { return nil }
        let middle = NColorValue(red: middle(\.red), green: middle(\.green), blue: middle(\.blue))
        let isPlain = colors.allSatisfy { max(abs($0.red - middle.red), abs($0.green - middle.green), abs($0.blue - middle.blue)) < 0.05 }
        return isPlain ? middle : nil
    }
}
