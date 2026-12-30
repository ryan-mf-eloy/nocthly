import CoreGraphics
import Foundation
import ImageIO
import NocthlyCore
import UniformTypeIdentifiers

/// A still and how dense it is, so that a Retina capture keeps its size in points when it is opened again.
public struct CapturedImage: Sendable {
    public var image: CGImage
    /// Pixels per point.
    public var scale: CGFloat

    public init(image: CGImage, scale: CGFloat = 1) {
        self.image = image
        self.scale = scale
    }

    /// Reads any image format macOS knows, and turns rotated photos upright.
    public init(data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw CaptureError.unreadableImage }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let orientation = (properties?[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        if orientation != 1 {
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: max(image.width, image.height),
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? image
        }
        let dpi = (properties?[kCGImagePropertyDPIWidth as String] as? NSNumber)?.doubleValue ?? Self.pointsPerInch
        self.init(image: image, scale: max(1, (dpi / Self.pointsPerInch * 4).rounded() / 4))
    }

    public var pixelSize: PixelSize { PixelSize(width: image.width, height: image.height) }

    /// - Parameter quality: 0 to 1, for the lossy formats.
    public func data(as format: AppSettings.Capture.ImageFormat, quality: Double = 0.9) throws -> Data {
        // JPEG has no transparency; without this the rounded corners of a window would turn black.
        let output = format == .jpeg ? try Self.flattened(image) : image
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            buffer as CFMutableData, format.contentType.identifier as CFString, 1, nil
        ) else { throw CaptureError.imageEncodingFailed }
        let dpi = Double(scale) * Self.pointsPerInch
        let properties: [String: Any] = [
            kCGImagePropertyDPIWidth as String: dpi,
            kCGImagePropertyDPIHeight as String: dpi,
            kCGImageDestinationLossyCompressionQuality as String: quality,
        ]
        CGImageDestinationAddImage(destination, output, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), buffer.length > 0 else { throw CaptureError.imageEncodingFailed }
        return buffer as Data
    }

    private static let pointsPerInch: Double = 72

    private static func flattened(_ image: CGImage) throws -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        guard let context = CGContext.bitmap(width: image.width, height: image.height, like: image) else {
            throw CaptureError.imageEncodingFailed
        }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(area)
        context.draw(image, in: area)
        guard let result = context.makeImage() else { throw CaptureError.imageEncodingFailed }
        return result
    }
}

extension AppSettings.Capture.ImageFormat {
    public var contentType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        }
    }
}

extension CGContext {
    /// An 8-bit RGBA bitmap in the colour space of `image`, or sRGB when that one cannot be drawn into.
    static func bitmap(width: Int, height: Int, like image: CGImage? = nil) -> CGContext? {
        func make(_ space: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        guard width > 0, height > 0 else { return nil }
        if let space = image?.colorSpace, space.model == .rgb, space.supportsOutput, let context = make(space) {
            return context
        }
        return CGColorSpace(name: CGColorSpace.sRGB).flatMap(make)
    }
}
