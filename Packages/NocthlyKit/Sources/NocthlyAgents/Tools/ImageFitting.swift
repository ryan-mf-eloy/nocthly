import Foundation
import NocthlyCore
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

/// Makes images small enough for every provider: a Retina screenshot is larger than some of them accept, and the
/// extra pixels cost tokens without helping the model.
public enum ImageFitting {
    static let longestSide = 2000

    public static func fit(_ image: ImageAttachment) -> ImageAttachment {
        #if canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(image.data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return image }
        let isAccepted = image.mimeType == "image/png" || image.mimeType == "image/jpeg"
        if isAccepted, max(width, height) <= longestSide, image.data.count <= 3_000_000 { return image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), longestSide),
        ]
        let output = NSMutableData()
        guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return image }
        CGImageDestinationAddImage(destination, scaled, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return image }
        return ImageAttachment(data: output as Data, mimeType: "image/jpeg")
        #else
        return image
        #endif
    }
}
