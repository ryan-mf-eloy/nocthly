import SwiftUI

/// The camera-housing silhouette: flares outwards where it meets the screen edge, rounds inwards at the bottom.
public struct NotchShape: Shape {
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat

    public init(topRadius: CGFloat, bottomRadius: CGFloat) {
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
    }

    public nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    public nonisolated func path(in rect: CGRect) -> Path {
        let top = min(topRadius, rect.width / 4, rect.height / 2)
        let bottom = min(bottomRadius, (rect.width - 2 * top) / 2, rect.height - top)
        let left = rect.minX + top
        let right = rect.maxX - top
        // Cubic handle length that gives a slightly squircular corner instead of a circular arc.
        let k: CGFloat = 0.36

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: left, y: rect.minY + top),
            control1: CGPoint(x: left - top * k, y: rect.minY),
            control2: CGPoint(x: left, y: rect.minY + top * k)
        )
        path.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
        path.addCurve(
            to: CGPoint(x: left + bottom, y: rect.maxY),
            control1: CGPoint(x: left, y: rect.maxY - bottom * k),
            control2: CGPoint(x: left + bottom * k, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: right, y: rect.maxY - bottom),
            control1: CGPoint(x: right - bottom * k, y: rect.maxY),
            control2: CGPoint(x: right, y: rect.maxY - bottom * k)
        )
        path.addLine(to: CGPoint(x: right, y: rect.minY + top))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: right, y: rect.minY + top * k),
            control2: CGPoint(x: right + top * k, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
