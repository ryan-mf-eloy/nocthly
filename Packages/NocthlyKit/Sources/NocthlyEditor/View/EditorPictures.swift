import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The images of a note, decoded at the size they are shown. Only local files: a note never makes the app call a server.
final class EditorPictures {
    enum State {
        case loading, missing
        case loaded(CGImage, size: CGSize)
    }

    /// Called with the path of an image that has just been read.
    var onChange: ((String) -> Void)?
    private let loaded = NSCache<NSString, Entry>()
    private var tasks: [String: Task<Void, Never>] = [:]
    private var broken: [String: URL] = [:]

    private final class Entry {
        let picture: ImageReader.Picture
        init(_ picture: ImageReader.Picture) { self.picture = picture }
    }

    init() { loaded.totalCostLimit = 64 * 1024 * 1024 }

    func state(of path: String, at url: URL?) -> State {
        if let entry = loaded.object(forKey: path as NSString) { return .loaded(entry.picture.image, size: entry.picture.size) }
        guard let url, url.isFileURL, broken[path] != url else { return .missing }
        if tasks[path] == nil {
            tasks[path] = Task { [weak self] in
                let picture = await ImageReader.read(url)
                guard !Task.isCancelled, let self else { return }
                tasks[path] = nil
                if let picture {
                    loaded.setObject(Entry(picture), forKey: path as NSString, cost: picture.image.width * picture.image.height * 4)
                } else {
                    broken[path] = url
                }
                onChange?(path)
            }
        }
        return .loading
    }

    func stop() {
        for task in tasks.values { task.cancel() }
        tasks = [:]
    }
}

nonisolated enum ImageReader {
    struct Picture: Sendable {
        var image: CGImage
        /// Of the original, in pixels.
        var size: CGSize
    }

    static let maximumBytes = 50 * 1024 * 1024

    /// Decodes outside the main actor, already reduced.
    @concurrent
    static func read(_ url: URL) async -> Picture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat, let height = properties[kCGImagePropertyPixelHeight] as? CGFloat
        else { return nil }
        // Twice the points is enough for every Mac display.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: PictureSize.maximum.width * 2,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // The orientation is already applied to the image, and not to the sizes in the file.
        let isTurned = (image.width > image.height) != (width > height) && image.width != image.height
        return Picture(image: image, size: isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
    }

    /// The contents of an image file dropped or pasted from Finder.
    @concurrent
    static func data(at url: URL) async -> Data? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maximumBytes,
              let data = try? Data(contentsOf: url) else { return nil }
        return isStorable(data) ? data : await converted(data)
    }

    /// PNG or JPEG, the formats the assistant can read too.
    static func isStorable(_ data: Data) -> Bool { data.starts(with: [0x89, 0x50, 0x4E, 0x47]) || data.starts(with: [0xFF, 0xD8, 0xFF]) }

    /// One of those two, from any other format. Off the main actor: a picture of a whole screen is felt.
    @concurrent
    static func converted(_ data: Data) async -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        if let orientation = properties?[kCGImagePropertyOrientation] as? Int, orientation != 1 {
            // The new file does not say how to turn the photo.
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(image.width, image.height),
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? image
        }
        // A photo from an iPhone would be about ten times larger as PNG.
        let isPhoto = CGImageSourceGetType(source).map { [UTType.heic.identifier, UTType.heif.identifier].contains($0 as String) } ?? false
        let type: UTType = isPhoto && properties?[kCGImagePropertyHasAlpha] as? Bool != true ? .jpeg : .png
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
