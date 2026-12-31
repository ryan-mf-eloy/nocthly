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
    /// Bread on a table, in the size that sites use for their pages.
    case loaf
    /// A card like the ones that sites make by themselves: a name and a face on white.
    case card
    /// The mark of a site made for white pages, on a transparent ground.
    case peaks
    /// Another one, made for dark pages.
    case wave
    /// The icon of an app, which has no corners.
    case sun

    public var width: Int {
        switch self {
        case .poster: 540
        case .dusk, .chart: 960
        case .loaf, .card: 1_200
        case .peaks, .wave: 640
        case .sun: 512
        }
    }

    public var height: Int {
        switch self {
        case .poster: 720
        case .dusk: 600
        case .chart: 640
        case .loaf, .card: 630
        case .peaks: 400
        case .wave: 240
        case .sun: 512
        }
    }

    private static let drawn = MutexBox<[DemoPicture: Data]>([:])

    /// As a PNG file. Every demo asks for it, and it is always the same.
    public var png: Data? {
        if let known = Self.drawn.withLock({ $0[self] }) { return known }
        let data = draw()
        Self.drawn.withLock { $0[self] = data }
        return data
    }

    /// The same, for who only opens files.
    public var file: URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-demo", directoryHint: .isDirectory), url = folder.appending(path: "\(self).png")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let png, (try? png.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    private func draw() -> Data? {
        let data = NSMutableData()
        guard let image, let file = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    public var image: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let size = CGSize(width: width, height: height)
        switch self {
        case .dusk: Self.drawDusk(in: context, size, space)
        case .poster: Self.drawPoster(in: context, size, space)
        case .chart: Self.drawChart(in: context, size)
        case .loaf: Self.drawLoaf(in: context, size, space)
        case .card: Self.drawCard(in: context, size)
        case .peaks: Self.drawPeaks(in: context, size)
        case .wave: Self.drawWave(in: context, size)
        case .sun: Self.drawSun(in: context, size)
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

    private static func drawLoaf(in context: CGContext, _ size: CGSize, _ space: CGColorSpace) {
        fill(context, size, [color(0xC79A6B), color(0xE3C7A1)], space)
        context.setFillColor(color(0x5B3820))
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: 190))
        for (hex, frame) in [
            (UInt32(0x3A2213), CGRect(x: 250, y: 82, width: 700, height: 120)), (0x8A4B1F, CGRect(x: 270, y: 104, width: 660, height: 360)), (0xC47A35, CGRect(x: 285, y: 142, width: 630, height: 326)),
        ] {
            context.setFillColor(color(hex))
            context.fillEllipse(in: frame)
        }
        context.setStrokeColor(color(0xF4DCB4))
        context.setLineWidth(24)
        context.setLineCap(.round)
        for x in [CGFloat(430), 570, 710] {
            context.move(to: CGPoint(x: x, y: 300))
            context.addQuadCurve(to: CGPoint(x: x + 84, y: 330), control: CGPoint(x: x + 44, y: 430))
            context.strokePath()
        }
    }

    private static func drawCard(in context: CGContext, _ size: CGSize) {
        context.setFillColor(color(0xFFFFFF))
        context.fill(CGRect(origin: .zero, size: size))
        for (hex, frame) in [
            (UInt32(0x16161D), CGRect(x: 90, y: 440, width: 640, height: 54)), (0x16161D, CGRect(x: 90, y: 350, width: 470, height: 54)),
            (0xB9B9C6, CGRect(x: 90, y: 250, width: 560, height: 26)), (0xB9B9C6, CGRect(x: 90, y: 205, width: 400, height: 26)), (0x34A853, CGRect(x: 90, y: 90, width: 300, height: 18)),
            (0xF4B942, CGRect(x: 390, y: 90, width: 160, height: 18)),
        ] {
            context.setFillColor(color(hex))
            context.fill(frame)
        }
        for (index, hex) in [UInt32(0x5B4DE0), 0xC9C4F7].enumerated() {
            let side = 230 - CGFloat(index) * 120
            context.setFillColor(color(hex))
            context.fillEllipse(in: CGRect(x: 990 - side / 2, y: 400 - side / 2, width: side, height: side))
        }
    }

    private static func drawPeaks(in context: CGContext, _ size: CGSize) {
        for (hex, points) in [(UInt32(0x24506E), [CGPoint(x: 300, y: 60), CGPoint(x: 450, y: 290), CGPoint(x: 600, y: 60)]), (0x10263A, [CGPoint(x: 40, y: 60), CGPoint(x: 230, y: 350), CGPoint(x: 420, y: 60)])] {
            context.move(to: points[0])
            for point in points.dropFirst() { context.addLine(to: point) }
            context.closePath()
            context.setFillColor(color(hex))
            context.fillPath()
        }
        context.setFillColor(color(0x10263A))
        context.fillEllipse(in: CGRect(x: 470, y: 296, width: 64, height: 64))
    }

    private static func drawWave(in context: CGContext, _ size: CGSize) {
        context.setLineWidth(38)
        context.setLineCap(.round)
        for (hex, y) in [(UInt32(0xFFFFFF), CGFloat(160)), (0x9BE3D0, 80)] {
            context.setStrokeColor(color(hex))
            context.move(to: CGPoint(x: 40, y: y))
            for x in stride(from: CGFloat(40), to: size.width - 80, by: 140) {
                context.addQuadCurve(to: CGPoint(x: x + 70, y: y), control: CGPoint(x: x + 35, y: y + 70))
                context.addQuadCurve(to: CGPoint(x: x + 140, y: y), control: CGPoint(x: x + 105, y: y - 70))
            }
            context.strokePath()
        }
    }

    private static func drawSun(in context: CGContext, _ size: CGSize) {
        context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 116, cornerHeight: 116, transform: nil))
        context.setFillColor(color(0xF4B942))
        context.fillPath()
        for (hex, frame) in [(UInt32(0x17324D), CGRect(x: 126, y: 126, width: 260, height: 260)), (0xE4572E, CGRect(x: 256, y: 236, width: 96, height: 96))] {
            context.setFillColor(color(hex))
            context.fillEllipse(in: frame)
        }
    }
}
#endif
