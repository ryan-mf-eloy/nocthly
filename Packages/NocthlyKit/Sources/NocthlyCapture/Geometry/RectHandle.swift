import CoreGraphics
import Foundation

/// The eight grips around a rectangle, in a coordinate system whose y axis points down.
public enum RectHandle: String, Codable, CaseIterable, Hashable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    public static let corners: [RectHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

    public var isCorner: Bool { Self.corners.contains(self) }

    public func position(in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * unit.x, y: rect.minY + rect.height * unit.y)
    }

    var unit: CGPoint {
        switch self {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: 0.5, y: 0)
        case .topRight: CGPoint(x: 1, y: 0)
        case .right: CGPoint(x: 1, y: 0.5)
        case .bottomRight: CGPoint(x: 1, y: 1)
        case .bottom: CGPoint(x: 0.5, y: 1)
        case .bottomLeft: CGPoint(x: 0, y: 1)
        case .left: CGPoint(x: 0, y: 0.5)
        }
    }

    /// The grip under `point`. Corners win over sides, so that small rectangles stay resizable both ways.
    public static func at(
        _ point: CGPoint, of rect: CGRect, tolerance: CGFloat, among handles: [RectHandle] = RectHandle.allCases
    ) -> RectHandle? {
        handles
            .map { (handle: $0, distance: $0.position(in: rect).distance(to: point)) }
            .filter { $0.distance <= tolerance }
            .min { ($0.handle.isCorner ? 0 : 1, $0.distance) < ($1.handle.isCorner ? 0 : 1, $1.distance) }?
            .handle
    }
}

extension CGRect {
    /// The rectangle after dragging one grip to `point`. The opposite side stays where it is and the
    /// result is always standardized, so a grip can be dragged past the other side.
    /// - Parameters:
    ///   - aspectRatio: width divided by height, kept when given.
    ///   - minimum: smallest side.
    ///   - bounds: the result never leaves it.
    public func resized(
        dragging handle: RectHandle, to point: CGPoint, aspectRatio: CGFloat? = nil, minimum: CGFloat = 0,
        within bounds: CGRect? = nil
    ) -> CGRect {
        let target = bounds.map(point.clamped(to:)) ?? point
        let anchor = CGPoint(
            x: handle.unit.x == 0 ? maxX : minX,
            y: handle.unit.y == 0 ? maxY : minY
        )
        if handle.isCorner {
            return .spanning(anchor, target, aspectRatio: aspectRatio, minimum: minimum, within: bounds)
        }

        let ratio = aspectRatio.flatMap { $0 > 0 ? $0 : nil }
        if handle == .left || handle == .right {
            let direction: CGFloat = target.x == anchor.x ? (handle == .left ? -1 : 1) : (target.x < anchor.x ? -1 : 1)
            var width = max(minimum, abs(target.x - anchor.x))
            var height = self.height
            if let ratio {
                height = width / ratio
                if let bounds, height > bounds.height { height = bounds.height; width = height * ratio }
            }
            let rect = CGRect(x: direction < 0 ? anchor.x - width : anchor.x, y: midY - height / 2, width: width, height: height)
            return bounds.map(rect.moved(inside:)) ?? rect
        }
        let direction: CGFloat = target.y == anchor.y ? (handle == .top ? -1 : 1) : (target.y < anchor.y ? -1 : 1)
        var height = max(minimum, abs(target.y - anchor.y))
        var width = self.width
        if let ratio {
            width = height * ratio
            if let bounds, width > bounds.width { width = bounds.width; height = width / ratio }
        }
        let rect = CGRect(x: midX - width / 2, y: direction < 0 ? anchor.y - height : anchor.y, width: width, height: height)
        return bounds.map(rect.moved(inside:)) ?? rect
    }

    /// The rectangle between a fixed corner and a moving one.
    static func spanning(
        _ anchor: CGPoint, _ point: CGPoint, aspectRatio: CGFloat? = nil, minimum: CGFloat = 0, within bounds: CGRect? = nil
    ) -> CGRect {
        let horizontal: CGFloat = point.x < anchor.x ? -1 : 1
        let vertical: CGFloat = point.y < anchor.y ? -1 : 1
        var width = max(minimum, abs(point.x - anchor.x))
        var height = max(minimum, abs(point.y - anchor.y))
        if let aspectRatio, aspectRatio > 0 {
            if width / aspectRatio >= height { height = width / aspectRatio } else { width = height * aspectRatio }
            if let bounds {
                let roomX = horizontal > 0 ? bounds.maxX - anchor.x : anchor.x - bounds.minX
                let roomY = vertical > 0 ? bounds.maxY - anchor.y : anchor.y - bounds.minY
                let factor = min(1, width > 0 ? roomX / width : 1, height > 0 ? roomY / height : 1)
                width *= max(0, factor)
                height *= max(0, factor)
            }
        }
        let rect = CGRect(
            x: horizontal < 0 ? anchor.x - width : anchor.x,
            y: vertical < 0 ? anchor.y - height : anchor.y,
            width: width, height: height
        )
        return bounds.map(rect.moved(inside:)) ?? rect
    }
}
