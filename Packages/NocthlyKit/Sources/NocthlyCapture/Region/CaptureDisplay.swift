import CoreGraphics
import Foundation

/// A display as the area picker sees it. Points, with the origin at the top left corner of the main display and
/// the y axis pointing down: the system that Core Graphics, ScreenCaptureKit and `CapturableWindow` share.
public struct CaptureDisplay: Hashable, Identifiable, Sendable {
    public var id: UInt32
    public var frame: CGRect
    /// Pixels per point.
    public var scale: CGFloat

    public init(id: UInt32, frame: CGRect, scale: CGFloat) {
        self.id = id
        self.frame = frame
        self.scale = scale
    }

    /// The displays in use right now, the main one first.
    public static func active() -> [CaptureDisplay] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            let mode = CGDisplayCopyDisplayMode(id)
            let scale = mode.flatMap { $0.width > 0 ? CGFloat($0.pixelWidth) / CGFloat($0.width) : nil } ?? 1
            return CaptureDisplay(id: id, frame: CGDisplayBounds(id), scale: scale)
        }
    }

    /// - Parameters:
    ///   - appKitFrame: `NSScreen.frame`, whose y axis points up.
    ///   - mainHeight: height of the screen whose frame starts at zero, `NSScreen.screens.first`.
    public init(id: UInt32, appKitFrame: CGRect, mainHeight: CGFloat, scale: CGFloat) {
        self.init(id: id, frame: Self.flipped(appKitFrame, mainHeight: mainHeight), scale: scale)
    }

    /// Converts a rect between the AppKit system and this one. The same formula works in both directions.
    public static func flipped(_ rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func flipped(_ point: CGPoint, mainHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: mainHeight - point.y)
    }

    /// From the shared system to this display's own, whose origin is its top left corner.
    public func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -frame.minX, dy: -frame.minY) }
    public func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }
    public func global(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + frame.minX, y: point.y + frame.minY) }

    /// The pixel under a point of the shared system, counted from the display's top left corner.
    public func pixel(at point: CGPoint) -> CGPoint {
        let place = local(point)
        return CGPoint(
            x: min(max(0, (place.x * scale).rounded(.down)), (frame.width * scale).rounded() - 1),
            y: min(max(0, (place.y * scale).rounded(.down)), (frame.height * scale).rounded() - 1)
        )
    }
}
