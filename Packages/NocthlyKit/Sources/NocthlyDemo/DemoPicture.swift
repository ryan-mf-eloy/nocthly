#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import NocthlyCore

/// Pictures for the demo and the scenes, drawn here so that they belong to nobody.
public enum DemoPicture: CaseIterable, Sendable {
    /// Hills at dusk, wide.
    case dusk
    /// A poster, tall.
    case poster
    /// Bars on white paper.
    case chart

    public var width: Int { self == .poster ? 540 : 960 }
    public var height: Int { self == .poster ? 720 : self == .dusk ? 600 : 640 }

    private static let drawn = MutexBox<[DemoPicture: Data]>([:])

    /// As a PNG file. Every demo asks for it, and it is always the same.
    public var png: Data? {
        if let known = Self.drawn.withLock({ $0[self] }) { return known }
        let data = draw()
        Self.drawn.withLock { $0[self] = data }
        return data
    }

    private func draw() -> Data? {
        let data = NSMutableData()
        guard let image, let file = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    private var image: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let size = CGSize(width: width, height: height)
        switch self {
        case .dusk: Self.drawDusk(in: context, size, space)
        case .poster: Self.drawPoster(in: context, size, space)
        case .chart: Self.drawChart(in: context, size)
        }
        return context.makeImage()
    }

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    /// From the bottom up, as Core Graphics counts.
    private static func fill(_ context: CGContext, _ size: CGSize, _ colors: [CGColor], _ space: CGColorSpace) {
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
    }

    private static func drawDusk(in context: CGContext, _ size: CGSize, _ space: CGColorSpace) {
        fill(context, size, [color(0xFFC48A), color(0xE57C8B), color(0x6A4C93), color(0x1E2148)], space)
        context.setFillColor(color(0xFFE9C4))
        context.fillEllipse(in: CGRect(x: size.width * 0.6, y: size.height * 0.36, width: 120, height: 120))
        for (index, hex) in [UInt32(0x7A4E86), 0x4A3A72, 0x231F48].enumerated() {
            let base = size.height * (0.42 - CGFloat(index) * 0.13), lift = size.height * 0.1
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: 0, y: base))
            for step in 0..<3 {
                let start = size.width * CGFloat(step) / 3, width = size.width / 3, isUp = (step + index).isMultiple(of: 2)
                context.addCurve(
                    to: CGPoint(x: start + width, y: base), control1: CGPoint(x: start + width * 0.35, y: base + (isUp ? lift : -lift)),
                    control2: CGPoint(x: start + width * 0.65, y: base + (isUp ? lift : -lift))
                )
            }
            context.addLine(to: CGPoint(x: size.width, y: 0))
            context.closePath()
            context.setFillColor(color(hex))
            context.fillPath()
        }
    }

    private static func drawPoster(in context: CGContext, _ size: CGSize, _ space: CGColorSpace) {
        fill(context, size, [color(0x0F2B46), color(0x1C6E7D), color(0xF2E3BC)], space)
        for (index, hex) in [UInt32(0xF4B942), 0xE4572E, 0x17324D].enumerated() {
            let side = size.width * (0.78 - CGFloat(index) * 0.22)
            context.setFillColor(color(hex, 0.92))
            context.fillEllipse(in: CGRect(x: (size.width - side) / 2 + CGFloat(index) * 25, y: size.height * 0.36 - side / 2 + CGFloat(index) * 68, width: side, height: side))
        }
    }

    private static func drawChart(in context: CGContext, _ size: CGSize) {
        context.setFillColor(color(0xFFFFFF))
        context.fill(CGRect(origin: .zero, size: size))
        let values: [CGFloat] = [0.34, 0.42, 0.38, 0.55, 0.61, 0.58, 0.74, 0.86], step = (size.width - 128) / CGFloat(values.count)
        for (index, value) in values.enumerated() {
            context.setFillColor(color(index == values.count - 1 ? 0x5B4DE0 : 0xC9C4F7))
            context.fill(CGRect(x: 64 + CGFloat(index) * step + 11, y: 88, width: step - 22, height: (size.height - 210) * value))
        }
        context.setFillColor(color(0x16161D))
        context.fill(CGRect(x: 75, y: size.height - 88, width: 264, height: 21))
        context.setFillColor(color(0xB9B9C6))
        context.fill(CGRect(x: 75, y: size.height - 120, width: 168, height: 13))
    }
}
#endif
