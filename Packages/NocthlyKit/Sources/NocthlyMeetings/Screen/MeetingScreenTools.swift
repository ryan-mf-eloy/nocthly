import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// What the screen watcher needs from the platform.
public struct MeetingScreenTools: Sendable {
    /// Decodes an image and scales it to `width` × `height` grey values, row by row from the top. `nil` when unreadable.
    public var thumbnail: @Sendable (_ image: Data, _ width: Int, _ height: Int) -> [UInt8]?
    /// The display that shows this area of the desktop (top-left origin, in points), or the main one for `nil`.
    public var display: @Sendable (_ area: CGRect?) -> UInt32?

    public init(
        thumbnail: @escaping @Sendable (_ image: Data, _ width: Int, _ height: Int) -> [UInt8]?,
        display: @escaping @Sendable (_ area: CGRect?) -> UInt32?
    ) {
        self.thumbnail = thumbnail
        self.display = display
    }
}

#if os(macOS)
extension MeetingScreenTools {
    /// ImageIO and Quartz. No permission needed: it only decodes images and asks where displays are.
    public static var system: MeetingScreenTools {
        MeetingScreenTools(
            thumbnail: { data, width, height in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { return nil }
                var pixels = [UInt8](repeating: 0, count: width * height)
                let isDrawn = pixels.withUnsafeMutableBytes { buffer in
                    guard let context = CGContext(
                        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
                    ) else { return false }
                    context.interpolationQuality = .high
                    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                    return true
                }
                return isDrawn ? pixels : nil
            },
            display: { area in
                guard let area else { return CGMainDisplayID() }
                var display = CGMainDisplayID()
                var count: UInt32 = 0
                let result = CGGetDisplaysWithRect(area, 1, &display, &count)
                return result == .success && count > 0 ? display : CGMainDisplayID()
            }
        )
    }
}
#endif
