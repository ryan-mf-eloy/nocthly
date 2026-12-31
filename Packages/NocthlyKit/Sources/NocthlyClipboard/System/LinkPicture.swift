#if os(macOS)
import Foundation
import ImageIO
import NocthlyCore
import UniformTypeIdentifiers

extension LinkPreviewer {
    /// - Parameter previews: keeps what the sites said, with each clip.
    public init(previews: any LinkPreviewsRepository, settings: SettingsStore) {
        self.init(
            previews: previews, settings: settings.reader, updates: { settings.updates() }, fetcher: LinkFetcher(shrink: { LinkPicture.redrawn($0) })
        )
    }
}

/// The picture of a site, drawn once with what ImageIO makes of it and written down again. What is kept has only pixels in
/// it: no place, no names, and nothing that was made to surprise who opens it.
enum LinkPicture {
    /// Never SVG, which can carry scripts and addresses, nor what cameras and printers use.
    private static let types: Set<String> = ["public.png", "public.jpeg", "com.compuserve.gif", "org.webmproject.webp", "public.heic", "public.avif"]
    /// A small file can unfold into a picture that fills the memory.
    private static let maximumPixels = 64_000_000
    /// Twice the largest place it is shown in.
    private static let side = 800

    static func redrawn(_ data: Data) -> Data? {
        let plain = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, plain),
              // What it is, and not what the site says it is.
              let type = CGImageSourceGetType(source), types.contains(type as String),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, plain) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              fits(width: width, height: height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary)
        else { return nil }
        let hasAlpha = ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, (hasAlpha ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }

    /// Smaller than this is a dot that counts visits.
    private static func fits(width: Int, height: Int) -> Bool {
        let (pixels, overflows) = width.multipliedReportingOverflow(by: height)
        return width >= 32 && height >= 32 && !overflows && pixels <= maximumPixels
    }
}
#endif
