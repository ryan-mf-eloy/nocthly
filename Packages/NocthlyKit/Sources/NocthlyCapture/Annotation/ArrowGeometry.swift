import CoreGraphics
import Foundation

/// The outline of an arrow: a shaft that widens towards a notched head.
enum ArrowGeometry {
    static func headLength(lineWidth: CGFloat, total: CGFloat) -> CGFloat {
        min(total, max(12, lineWidth * 4.5))
    }

    /// Seven points, starting at the tail. Empty when the arrow has no length.
    static func outline(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) -> [CGPoint] {
        let axis = end - start
        let length = axis.length
        guard length > 0 else { return [] }
        let forward = CGSize(width: axis.width / length, height: axis.height / length)
        let side = CGSize(width: -forward.height, height: forward.width)
        let head = headLength(lineWidth: lineWidth, total: length)

        func point(along distance: CGFloat, aside offset: CGFloat) -> CGPoint {
            CGPoint(
                x: start.x + forward.width * distance + side.width * offset,
                y: start.y + forward.height * distance + side.height * offset
            )
        }
        let tail = lineWidth * 0.25
        let neck = min(lineWidth * 0.6, head * 0.3)
        let barb = head * 0.5
        return [
            point(along: 0, aside: -tail),
            point(along: length - head * 0.82, aside: -neck),
            point(along: length - head, aside: -barb),
            point(along: length, aside: 0),
            point(along: length - head, aside: barb),
            point(along: length - head * 0.82, aside: neck),
            point(along: 0, aside: tail),
        ]
    }
}
