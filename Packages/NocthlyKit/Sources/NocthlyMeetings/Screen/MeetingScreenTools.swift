import Foundation
import NocthlyCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// What the screen watcher needs from the platform, besides `CaptureService`.
public struct MeetingScreenTools: Sendable {
    /// Whether the Mac lets Nocthly see the screen. Must find out without macOS asking anybody.
    public var canSee: @Sendable () async -> Bool
    /// See `WindowWatching`.
    public var windows: @Sendable () async -> [WindowSnapshot]
    public var glance: @Sendable (_ window: UInt32, _ width: Int) async throws -> GreyImage
    /// Decodes an image and scales it. `nil` when unreadable.
    public var thumbnail: @Sendable (_ image: Data, _ width: Int, _ height: Int) -> GreyImage?
    /// Cuts a part out of an image, in 0…1 from the top left. `nil` when unreadable.
    public var crop: @Sendable (_ image: Data, _ area: CGRect) -> Data?
    /// The display that shows this area of the desktop (top-left origin, in points), or the main one for `nil`.
    public var display: @Sendable (_ area: CGRect?) -> UInt32?

    public init(
        canSee: @escaping @Sendable () async -> Bool, windows: @escaping @Sendable () async -> [WindowSnapshot],
        glance: @escaping @Sendable (_ window: UInt32, _ width: Int) async throws -> GreyImage,
        thumbnail: @escaping @Sendable (_ image: Data, _ width: Int, _ height: Int) -> GreyImage?,
        crop: @escaping @Sendable (_ image: Data, _ area: CGRect) -> Data?,
        display: @escaping @Sendable (_ area: CGRect?) -> UInt32?
    ) {
        self.canSee = canSee
        self.windows = windows
        self.glance = glance
        self.thumbnail = thumbnail
        self.crop = crop
        self.display = display
    }
}

#if os(macOS)
extension MeetingScreenTools {
    /// ImageIO and Quartz for the images, and `watching` for the windows.
    public static func system(watching: any WindowWatching, canSee: @escaping @Sendable () async -> Bool) -> MeetingScreenTools {
        MeetingScreenTools(
            canSee: canSee, windows: { await watching.allWindows() }, glance: { try await watching.glance(at: $0, width: $1) },
            thumbnail: { data, width, height in
                guard width > 0, height > 0, let image = decoded(data) else { return nil }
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
                return isDrawn ? GreyImage(width: width, height: height, pixels: pixels) : nil
            },
            crop: { data, area in
                guard let image = decoded(data) else { return nil }
                let size = CGSize(width: image.width, height: image.height)
                let pixels = CGRect(
                    x: area.minX * size.width, y: area.minY * size.height, width: area.width * size.width, height: area.height * size.height
                ).integral.intersection(CGRect(origin: .zero, size: size))
                let data = NSMutableData()
                guard !pixels.isEmpty, let part = image.cropping(to: pixels),
                      let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)
                else { return nil }
                CGImageDestinationAddImage(destination, part, nil)
                return CGImageDestinationFinalize(destination) ? data as Data : nil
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

    private static func decoded(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
#endif
