import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

/// The shape of an encoded picture, from its first bytes: a cover is a square and a frame of a video is wide.
enum PictureShape {
    /// Width divided by height. `nil` when the picture cannot be read.
    static func of(_ data: Data) -> Double? {
        guard let size = png(data) ?? jpeg(data) ?? other(data), size.width > 0, size.height > 0 else { return nil }
        return Double(size.width) / Double(size.height)
    }

    private typealias Size = (width: Int, height: Int)

    private static func png(_ data: Data) -> Size? {
        guard data.count >= 24, data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        return (number(data, 16, 4), number(data, 20, 4))
    }

    /// Goes from one segment to the next until the one that has the size.
    private static func jpeg(_ data: Data) -> Size? {
        guard data.starts(with: [0xFF, 0xD8]) else { return nil }
        var position = 2
        while position + 9 <= data.count {
            guard number(data, position, 1) == 0xFF else { return nil }
            let marker = number(data, position + 1, 1)
            switch marker {
            case 0xFF: position += 1
            case 0xC0...0xCF where ![0xC4, 0xC8, 0xCC].contains(marker):
                return (number(data, position + 7, 2), number(data, position + 5, 2))
            default: position += 2 + number(data, position + 2, 2)
            }
        }
        return nil
    }

    private static func number(_ data: Data, _ offset: Int, _ count: Int) -> Int {
        data[(data.startIndex + offset)...].prefix(count).reduce(0) { $0 << 8 | Int($1) }
    }

    private static func other(_ data: Data) -> Size? {
        #if canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (width, height)
        #else
        return nil
        #endif
    }
}
