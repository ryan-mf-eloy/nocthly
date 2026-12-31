import CoreGraphics
import Foundation

public struct PixelSize: Codable, Hashable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public init(points: CGSize, scale: CGFloat) {
        self.init(width: Int((points.width * scale).rounded()), height: Int((points.height * scale).rounded()))
    }

    public var cgSize: CGSize { CGSize(width: width, height: height) }

    /// Video encoders reject odd dimensions.
    var even: PixelSize { PixelSize(width: max(2, width & ~1), height: max(2, height & ~1)) }

    /// Shrinks to fit a box in whichever orientation suits the content. Never enlarges.
    func fitted(longSide: Int, shortSide: Int) -> PixelSize {
        guard width > 0, height > 0 else { return self }
        let factor = min(
            1,
            CGFloat(longSide) / CGFloat(max(width, height)),
            CGFloat(shortSide) / CGFloat(min(width, height))
        )
        guard factor < 1 else { return self }
        return PixelSize(
            width: max(1, Int((CGFloat(width) * factor).rounded())),
            height: max(1, Int((CGFloat(height) * factor).rounded()))
        )
    }
}

extension CGRect {
    /// The same area on the pixel grid of a display, inside `bounds`. Both are in points.
    /// - Parameter even: trims one pixel where needed so that both sides have an even pixel count.
    func pixelAligned(scale: CGFloat, within bounds: CGRect, even: Bool = false) -> CGRect? {
        guard scale > 0 else { return nil }
        let area = standardized
        let left = max((area.minX * scale).rounded(), (bounds.minX * scale).rounded())
        let top = max((area.minY * scale).rounded(), (bounds.minY * scale).rounded())
        let right = min((area.maxX * scale).rounded(), (bounds.maxX * scale).rounded())
        let bottom = min((area.maxY * scale).rounded(), (bounds.maxY * scale).rounded())
        var width = right - left
        var height = bottom - top
        if even {
            width -= width.truncatingRemainder(dividingBy: 2)
            height -= height.truncatingRemainder(dividingBy: 2)
        }
        guard width >= 1, height >= 1 else { return nil }
        return CGRect(x: left / scale, y: top / scale, width: width / scale, height: height / scale)
    }

    /// The smallest rect of whole pixels that covers this one.
    var roundedOut: CGRect {
        let area = standardized
        let left = area.minX.rounded(.down)
        let top = area.minY.rounded(.down)
        return CGRect(x: left, y: top, width: area.maxX.rounded(.up) - left, height: area.maxY.rounded(.up) - top)
    }

    var center: CGPoint { CGPoint(x: midX, y: midY) }

    /// Moves the rect the least possible so that it lies inside `bounds`.
    func moved(inside bounds: CGRect) -> CGRect {
        var result = self
        result.origin.x = min(max(minX, bounds.minX), max(bounds.minX, bounds.maxX - width))
        result.origin.y = min(max(minY, bounds.minY), max(bounds.minY, bounds.maxY - height))
        return result
    }
}

extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGSize) -> CGPoint { CGPoint(x: lhs.x + rhs.width, y: lhs.y + rhs.height) }
    static func - (lhs: CGPoint, rhs: CGPoint) -> CGSize { CGSize(width: lhs.x - rhs.x, height: lhs.y - rhs.y) }

    func distance(to other: CGPoint) -> CGFloat { (self - other).length }

    func distance(toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let segment = end - start
        let squared = segment.width * segment.width + segment.height * segment.height
        guard squared > 0 else { return distance(to: start) }
        let offset = self - start
        let position = min(1, max(0, (offset.width * segment.width + offset.height * segment.height) / squared))
        return distance(to: CGPoint(x: start.x + segment.width * position, y: start.y + segment.height * position))
    }

    func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(x, rect.minX), rect.maxX), y: min(max(y, rect.minY), rect.maxY))
    }
}

extension CGSize {
    var length: CGFloat { (width * width + height * height).squareRoot() }
}
