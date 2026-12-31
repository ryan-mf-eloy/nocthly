import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A window of any app as the window server knows it: palettes, bars and hidden ones included.
public struct WindowSnapshot: Hashable, Identifiable, Sendable {
    public var id: UInt32
    public var title: String
    public var bundleID: String
    /// Points from the top left of the main display.
    public var frame: CGRect
    /// `false` when it is minimised, on another Space or closed but kept by its app.
    public var isOnScreen: Bool
    /// 0 for ordinary windows, more for those that float over them.
    public var layer: Int

    public init(id: UInt32, title: String, bundleID: String, frame: CGRect, isOnScreen: Bool = true, layer: Int = 0) {
        self.id = id
        self.title = title
        self.bundleID = bundleID
        self.frame = frame
        self.isOnScreen = isOnScreen
        self.layer = layer
    }
}

/// A small picture without colour, row by row from the top.
public struct GreyImage: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    /// `nil` when the pixels do not fill the size.
    public init?(width: Int, height: Int, pixels: [UInt8]) {
        guard width > 0, height > 0, pixels.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}

/// Looking at a window again and again, for far less than a screenshot costs.
public protocol WindowWatching: Sendable {
    /// Those on screen first, front to back. macOS asks nobody for this; without permission to see the screen the
    /// titles are empty.
    func allWindows() async -> [WindowSnapshot]
    /// The window scaled down to `width` pixels. Without permission to see the screen macOS may ask for it.
    func glance(at window: UInt32, width: Int) async throws -> GreyImage
}
