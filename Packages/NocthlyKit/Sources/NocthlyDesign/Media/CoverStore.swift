import AppKit
import ImageIO
import NocthlyCore

/// A cover that is ready to be drawn, and its colours.
public nonisolated struct CoverArt: Sendable {
    /// `nil` when the app sent none, or one that cannot be read. A sleeve is drawn instead.
    public let image: CGImage?
    /// The same for a few points of screen, where the large one would look rough.
    public let small: CGImage?
    public let colors: CoverColors

    /// Width over height. `nil` without a picture.
    public var ratio: Double? {
        image.flatMap { $0.height > 0 ? Double($0.width) / Double($0.height) : nil }
    }
}

/// Turns what the players send into pictures and colours, once for each track, and keeps the last ones.
public final class CoverStore {
    public static let shared = CoverStore()

    private struct Key: Hashable {
        var track: String
        /// The picture of a track can come late, or be corrected.
        var bytes: Int
        var digest: Int

        init?(_ playing: NowPlaying) {
            guard let artwork = playing.artwork else { return nil }
            track = playing.id
            bytes = artwork.count
            digest = artwork.hashValue
        }
    }

    /// The one on screen, the ones before it, and room to go back.
    private static let limit = 6

    private let decode: @Sendable (Data) async -> CoverArt?
    private let sleeve: (NowPlaying) -> CoverColors
    /// The last used is at the end.
    private var kept: [(key: Key, art: CoverArt)] = []
    private var running: [Key: Task<CoverArt?, Never>] = [:]

    public convenience init() {
        self.init(decode: { await CoverDecoder.art(from: $0) }, sleeve: { AppIcons.shared.colors(of: $0.appID, name: $0.appName) })
    }

    /// - Parameters:
    ///   - decode: `nil` for something that is not a picture.
    ///   - sleeve: the colours for something without a cover.
    init(decode: @escaping @Sendable (Data) async -> CoverArt?, sleeve: @escaping (NowPlaying) -> CoverColors) {
        self.decode = decode
        self.sleeve = sleeve
    }

    /// What can be drawn right now, without a flicker. `nil` while the picture has not been read.
    public func ready(_ playing: NowPlaying) -> CoverArt? {
        guard let key = Key(playing) else {
            // Some apps leave the picture out of what they say later about the same track.
            return kept.last { $0.key.track == playing.id }?.art ?? drawn(playing)
        }
        guard let index = kept.firstIndex(where: { $0.key == key }) else { return nil }
        let found = kept.remove(at: index)
        kept.append(found)
        return found.art
    }

    public func art(for playing: NowPlaying) async -> CoverArt {
        if let ready = ready(playing) { return ready }
        guard let key = Key(playing), let data = playing.artwork else { return drawn(playing) }
        // The notch, Home and the player ask for the same one at the same time.
        let task = running[key] ?? Task { [decode] in await decode(data) }
        running[key] = task
        let art = await task.value ?? drawn(playing)
        if running.removeValue(forKey: key) != nil {
            kept.append((key, art))
            if kept.count > Self.limit { kept.removeFirst() }
        }
        return art
    }

    private func drawn(_ playing: NowPlaying) -> CoverArt { CoverArt(image: nil, small: nil, colors: sleeve(playing)) }
}

nonisolated enum CoverDecoder {
    /// Pixels of the longest side: a video frame of the player on a Retina display.
    static let largeSide = 640
    static let smallSide = 96
    /// Pixels of each side of the copy that the colours are read from.
    static let sampleSide = 40

    @concurrent static func art(from data: Data) async -> CoverArt? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = thumbnail(of: source, side: largeSide)
        else { return nil }
        let small = thumbnail(of: source, side: smallSide) ?? image
        return CoverArt(image: image, small: small, colors: CoverColors(pixels: pixels(of: small)))
    }

    /// Reads only as many pixels as needed: some players send covers of 3000.
    private static func thumbnail(of source: CGImageSource, side: Int) -> CGImage? {
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceShouldCacheImmediately as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The whole picture squeezed into a small square, for `CoverColors`.
    static func pixels(of image: CGImage) -> [UInt8] {
        let side = sampleSide
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        return (0..<side).flatMap { row in Array(UnsafeBufferPointer(start: bytes + row * context.bytesPerRow, count: side * 4)) }
    }
}
