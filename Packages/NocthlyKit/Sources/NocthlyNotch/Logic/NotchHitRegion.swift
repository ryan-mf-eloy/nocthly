import CoreGraphics

/// The part of the transparent window that takes clicks: the black shape and the navigation pill below it.
nonisolated struct NotchHitRegion: Equatable, Sendable {
    /// Space between the panel and the navigation pill.
    static let navigationGap: CGFloat = 10

    /// Window frame in screen coordinates, origin at the bottom left.
    var canvas: CGRect
    var shape: NotchMetrics
    /// Size of the pill, `nil` when it is not on screen.
    var navigation: CGSize?

    func contains(_ point: CGPoint) -> Bool {
        let x = abs(point.x - canvas.midX)
        // The topmost row of a screen reports y == maxY, so this is zero there and still inside.
        let y = canvas.maxY - point.y
        return shapeContains(x: x, y: y) || navigationContains(x: x, y: y)
    }

    private func shapeContains(x: CGFloat, y: CGFloat) -> Bool {
        let halfWidth = shape.bodyWidth / 2
        guard shape.height > 0, y >= 0, y <= shape.height, x <= halfWidth else { return false }
        let radius = min(shape.bottomRadius, halfWidth, shape.height)
        let dx = x - (halfWidth - radius)
        let dy = y - (shape.height - radius)
        guard dx > 0, dy > 0 else { return true }
        return dx * dx + dy * dy <= radius * radius
    }

    private func navigationContains(x: CGFloat, y: CGFloat) -> Bool {
        guard let navigation, navigation.width > 0, navigation.height > 0 else { return false }
        let top = shape.height + Self.navigationGap
        return x <= navigation.width / 2 && y >= top && y <= top + navigation.height
    }
}
