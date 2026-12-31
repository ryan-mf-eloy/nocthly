import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What a screen tells us about its camera housing, in screen points.
public struct ScreenMetrics: Equatable, Sendable {
    public var frame: CGRect
    public var topSafeInset: CGFloat
    /// Width of the usable menu-bar strip at each side of the notch, when the screen has one.
    public var auxiliaryLeftWidth: CGFloat?
    public var auxiliaryRightWidth: CGFloat?
    public var menuBarHeight: CGFloat

    public init(
        frame: CGRect,
        topSafeInset: CGFloat,
        auxiliaryLeftWidth: CGFloat?,
        auxiliaryRightWidth: CGFloat?,
        menuBarHeight: CGFloat
    ) {
        self.frame = frame
        self.topSafeInset = topSafeInset
        self.auxiliaryLeftWidth = auxiliaryLeftWidth
        self.auxiliaryRightWidth = auxiliaryRightWidth
        self.menuBarHeight = menuBarHeight
    }
}

/// The rectangle Nocthly disguises itself as.
public struct NotchGeometry: Equatable, Sendable {
    public var size: CGSize
    /// Horizontal center of the notch in screen coordinates.
    public var centerX: CGFloat
    /// Top edge of the screen in screen coordinates (AppKit, origin at the bottom left).
    public var topY: CGFloat
    public var isPhysical: Bool

    public init(size: CGSize, centerX: CGFloat, topY: CGFloat, isPhysical: Bool) {
        self.size = size
        self.centerX = centerX
        self.topY = topY
        self.isPhysical = isPhysical
    }

    /// Fallback pill for screens without a camera housing.
    public static let virtualWidth: CGFloat = 190

    public static func resolve(_ screen: ScreenMetrics) -> NotchGeometry {
        if screen.topSafeInset > 0,
           let left = screen.auxiliaryLeftWidth,
           let right = screen.auxiliaryRightWidth,
           screen.frame.width - left - right > 0 {
            return NotchGeometry(
                size: CGSize(width: screen.frame.width - left - right, height: screen.topSafeInset),
                centerX: screen.frame.minX + left + (screen.frame.width - left - right) / 2,
                topY: screen.frame.maxY,
                isPhysical: true
            )
        }
        return NotchGeometry(
            size: CGSize(width: virtualWidth, height: max(screen.menuBarHeight, 24)),
            centerX: screen.frame.midX,
            topY: screen.frame.maxY,
            isPhysical: false
        )
    }

    /// Frame of the fixed, transparent window the notch is drawn in.
    public func canvasFrame(size canvas: CGSize) -> CGRect {
        CGRect(
            x: (centerX - canvas.width / 2).rounded(),
            y: topY - canvas.height,
            width: canvas.width,
            height: canvas.height
        )
    }
}
