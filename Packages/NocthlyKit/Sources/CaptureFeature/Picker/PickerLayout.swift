import CoreGraphics
import NocthlyCapture

/// Where the pieces of the overlay go. Points of one display, origin at its top left corner.
nonisolated enum PickerLayout {
    enum BarEdge: Hashable, Sendable { case top, bottom }

    static let gap: CGFloat = 8
    static let strip: CGFloat = 44
    /// The strip at its longest, with the hint beside it.
    static let bar = CGSize(width: 460, height: strip + gap + 24)
    /// Clears the menu bar and the camera housing.
    static let barInset: CGFloat = 52

    /// The four rectangles around the part that stays bright. Without one the whole display is dimmed.
    static func shade(around hole: CGRect?, in size: CGSize) -> [CGRect] {
        let bounds = CGRect(origin: .zero, size: size)
        guard let hole = hole?.intersection(bounds), !hole.isNull, hole.width > 0, hole.height > 0 else {
            return [bounds, .zero, .zero, .zero]
        }
        return [
            CGRect(x: 0, y: 0, width: size.width, height: hole.minY),
            CGRect(x: 0, y: hole.maxY, width: size.width, height: size.height - hole.maxY),
            CGRect(x: 0, y: hole.minY, width: hole.minX, height: hole.height),
            CGRect(x: hole.maxX, y: hole.minY, width: size.width - hole.maxX, height: hole.height),
        ]
    }

    /// Edges on whole pixels, so that a one-point line is never blurred.
    static func crisp(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard scale > 0 else { return rect }
        func snap(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let left = snap(rect.minX)
        let top = snap(rect.minY)
        return CGRect(x: left, y: top, width: snap(rect.maxX) - left, height: snap(rect.maxY) - top)
    }

    /// Centred under the area; above it when there is no room, and inside when there is none there either.
    /// - Parameter bar: where the options are, if they are on this display. The label never goes under them.
    static func label(_ size: CGSize, for rect: CGRect, in bounds: CGSize, avoiding bar: CGRect? = nil) -> CGRect {
        let x = min(max(gap, rect.midX - size.width / 2), max(gap, bounds.width - size.width - gap))
        let outside = [rect.maxY + gap, rect.minY - gap - size.height].filter { $0 >= gap && $0 + size.height + gap <= bounds.height }
        let lowest = max(gap, min(rect.maxY, bounds.height) - gap - size.height)
        let places = (outside + [lowest, max(rect.minY, 0) + gap]).map { CGRect(origin: CGPoint(x: x, y: $0), size: size) }
        return places.first { bar?.intersects($0) != true } ?? CGRect(origin: CGPoint(x: x, y: lowest), size: size)
    }

    /// Beside the pointer: down and to the right, changing sides near the edges so that it is always whole.
    static func magnifier(_ size: CGSize, at pointer: CGPoint, in bounds: CGSize) -> CGRect {
        let distance: CGFloat = 22
        var x = pointer.x + distance
        var y = pointer.y + distance
        if x + size.width + gap > bounds.width { x = pointer.x - distance - size.width }
        if y + size.height + gap > bounds.height { y = pointer.y - distance - size.height }
        return CGRect(origin: CGPoint(x: max(gap, x), y: max(gap, y)), size: size)
    }

    /// The bar stays at the bottom unless the chosen area is there and the top is free.
    static func barEdge(avoiding rect: CGRect?, in bounds: CGSize) -> BarEdge {
        guard let rect else { return .bottom }
        func isFree(_ edge: BarEdge) -> Bool { !barRect(edge, in: bounds).insetBy(dx: -gap, dy: -gap).intersects(rect) }
        return !isFree(.bottom) && isFree(.top) ? .top : .bottom
    }

    static func barRect(_ edge: BarEdge, in bounds: CGSize) -> CGRect {
        let y = edge == .top ? barInset : bounds.height - barInset - bar.height
        return CGRect(x: (bounds.width - bar.width) / 2, y: y, width: bar.width, height: bar.height)
    }

    /// The part of a still to enlarge and where it lands in a square of `side` points. The still may end before
    /// the magnified square does.
    static func magnified(_ area: CGRect, of image: PixelSize, side: CGFloat) -> (source: CGRect, target: CGRect)? {
        let source = area.intersection(CGRect(origin: .zero, size: image.cgSize))
        guard !source.isNull, source.width > 0, source.height > 0, area.width > 0 else { return nil }
        let factor = side / area.width
        return (source, CGRect(
            x: (source.minX - area.minX) * factor, y: (source.minY - area.minY) * factor,
            width: source.width * factor, height: source.height * factor
        ))
    }
}
