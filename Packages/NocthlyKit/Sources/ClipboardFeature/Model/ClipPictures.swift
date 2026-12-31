import CoreGraphics
import Foundation
import ImageIO
import NocthlyCore

/// Small versions of the images that were copied: made away from the interface, a few at a time, and kept within a budget.
final class ClipPictures {
    typealias Decoder = @Sendable (URL, Int) async -> CGImage?

    private struct Key: Hashable {
        var id: UUID
        var side: Int
    }

    private struct Entry {
        var image: CGImage
        var use: Int
        var cost: Int { image.width * image.height * 4 }
    }

    /// The pictures stay ready while the panel is closed, so it opens with them.
    static let shared = ClipPictures()

    private let budget: Int
    private let decode: Decoder
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var entries: [Key: Entry] = [:]
    private var covers: [UUID: LinkCover] = [:]
    private var uses = 0

    /// - Parameters:
    ///   - budget: bytes of pixels.
    ///   - parallel: how many are read at once.
    init(budget: Int = 32 * 1024 * 1024, parallel: Int = 3, decode: @escaping Decoder = ClipPictures.read) {
        self.budget = budget
        self.decode = decode
        free = max(1, parallel)
    }

    var count: Int { entries.count }
    private(set) var cost = 0

    /// What is ready now, to show without a flicker.
    func ready(_ id: UUID, side: Int) -> CGImage? {
        let key = Key(id: id, side: side)
        guard let image = entries[key]?.image else { return nil }
        uses += 1
        entries[key]?.use = uses
        return image
    }

    /// - Parameters:
    ///   - side: the longest side, in pixels.
    ///   - url: where the file is. Asked for only when the picture has to be made.
    func image(of id: UUID, side: Int, url: () -> URL?) async -> CGImage? {
        if let image = ready(id, side: side) { return image }
        await turn()
        defer { next() }
        // Tiles pass by while scrolling. Those that are gone when their turn comes cost nothing.
        guard !Task.isCancelled else { return nil }
        if let image = ready(id, side: side) { return image }
        guard let url = url(), let image = await decode(url, side) else { return nil }
        store(image, for: Key(id: id, side: side))
        return image
    }

    // MARK: Pictures of sites

    /// The picture that a site has for a link, and how it is shown.
    struct Site {
        var image: CGImage
        var cover: LinkCover
    }

    func readySite(of id: UUID, side: Int) -> Site? {
        guard let cover = covers[id], let image = ready(id, side: side) else { return nil }
        return Site(image: image, cover: cover)
    }

    func site(of id: UUID, side: Int, url: URL) async -> Site? {
        guard let image = await image(of: id, side: side, url: { url }) else { return nil }
        if covers[id] == nil { covers[id] = await LinkCover.of(image) }
        return covers[id].map { Site(image: image, cover: $0) }
    }

    // MARK: Forgetting

    func forget(_ id: UUID) {
        covers[id] = nil
        for key in entries.keys where key.id == id { drop(key) }
    }

    func forgetAll() {
        covers = [:]
        entries = [:]
        cost = 0
    }

    private func store(_ image: CGImage, for key: Key) {
        drop(key)
        uses += 1
        let entry = Entry(image: image, use: uses)
        entries[key] = entry
        cost += entry.cost
        while cost > budget, entries.count > 1, let oldest = entries.min(by: { $0.value.use < $1.value.use })?.key { drop(oldest) }
    }

    private func drop(_ key: Key) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        cost -= entry.cost
    }

    private func turn() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }

    private func next() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }

    /// Reads only as many pixels as needed: a whole screen is never decoded for a small picture.
    @concurrent nonisolated static func read(_ url: URL, side: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceShouldCacheImmediately as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
