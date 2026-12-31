import Foundation
import ImageIO

nonisolated extension URL {
    /// `data:`, where the picture is the address. Nothing is asked of any server.
    var isInlineImage: Bool { scheme?.lowercased() == "data" }
}

/// A picture that came inside the result of a tool. Whoever wrote the result chose these bytes, so only what ImageIO
/// draws as pixels gets through: never SVG, which can carry scripts and addresses.
nonisolated enum InlineImage {
    static let maximumBytes = 10 * 1024 * 1024
    /// A small file can unfold into a picture that fills the memory.
    static let maximumPixels = 64_000_000
    static let types = [
        "image/png": "public.png", "image/jpeg": "public.jpeg", "image/jpg": "public.jpeg", "image/gif": "com.compuserve.gif",
        "image/webp": "org.webmproject.webp", "image/heic": "public.heic",
    ]

    /// `data:image/png;base64,…`, and nothing else.
    static func contents(of url: URL) -> Data? {
        let text = url.absoluteString
        guard url.isInlineImage, text.utf8.count <= maximumBytes / 3 * 4 + 128, let comma = text.firstIndex(of: ",") else { return nil }
        let head = text[..<comma].lowercased().dropFirst("data:".count).split(separator: ";", omittingEmptySubsequences: false)
        guard let type = head.first, types[String(type)] != nil, head.last == "base64" else { return nil }
        let body = text[text.index(after: comma)...]
        guard let data = Data(base64Encoded: body.removingPercentEncoding ?? String(body)), !data.isEmpty, data.count <= maximumBytes else { return nil }
        return data
    }

    static func source(of url: URL) throws -> CGImageSource {
        guard let data = contents(of: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
              // What it is, and not what the address says it is.
              let type = CGImageSourceGetType(source), types.values.contains(type as String),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              fits(width: width, height: height)
        else { throw URLError(.cannotDecodeContentData) }
        return source
    }

    static func fits(width: Int, height: Int) -> Bool {
        let (pixels, overflows) = width.multipliedReportingOverflow(by: height)
        return width > 0 && height > 0 && !overflows && pixels <= maximumPixels
    }
}
