import CoreGraphics
import Foundation
import ImageIO

/// Small greyscale versions of images, to compare screenshots by their content.
public enum PNGPixels {
    /// Decodes an image and scales it to `width` × `height` grey values, row by row from the top. `nil` when unreadable.
    public static func grayscale(_ data: Data, width: Int, height: Int) -> [UInt8]? {
        guard width > 0, height > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            // Averages the source pixels; without it a few of them would decide the whole thumbnail.
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? pixels : nil
    }
}
