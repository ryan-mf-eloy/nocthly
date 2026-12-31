import CoreGraphics
import Foundation
import ImageIO
import NocthlyCapture
import NocthlyCore

/// Small pictures of the captures: made off the main thread, a few at a time, and kept within a budget.
@MainActor
final class ThumbnailStore {
    struct Limits {
        var count = 200
        /// Bytes of pixels.
        var cost = 48 * 1024 * 1024
        var parallel = 3
    }

    typealias Decoder = @Sendable (CaptureItem, CGFloat) async -> CGImage?

    private struct Key: Hashable {
        var url: URL
        var side: CGFloat
    }

    private struct Entry {
        var image: CGImage
        /// When the file had this look.
        var stamp: Date?
        var use: Int
        var cost: Int { image.width * image.height * 4 }
    }

    /// A picture being made, or waiting for its turn.
    private final class Job {
        var task: Task<CGImage?, Never>?
        /// Cells on screen that want it.
        var audience = 0
        /// Resumed with false when everyone left before the turn came.
        var turn: CheckedContinuation<Bool, Never>?
        var hasStarted = false
    }

    static let shared = ThumbnailStore()

    private let limits: Limits
    private let decode: Decoder
    private let stamp: @Sendable (URL) async -> Date?
    private var entries: [Key: Entry] = [:]
    private var jobs: [Key: Job] = [:]
    private var uses = 0
    private var free: Int
    private var waiting: [Job] = []

    init(
        limits: Limits = Limits(), decode: @escaping Decoder = ThumbnailDecoder.thumbnail,
        stamp: @escaping @Sendable (URL) async -> Date? = { await CaptureStore.stamp(of: $0) }
    ) {
        self.limits = limits
        self.decode = decode
        self.stamp = stamp
        free = max(1, limits.parallel)
    }

    var count: Int { entries.count }
    var cost: Int { entries.values.reduce(0) { $0 + $1.cost } }

    /// What is ready now, to show without a flicker. It may be of an older version of the file.
    func ready(_ item: CaptureItem, side: CGFloat) -> CGImage? {
        let key = Key(url: item.fileURL, side: side)
        guard var entry = entries[key] else { return nil }
        uses += 1
        entry.use = uses
        entries[key] = entry
        return entry.image
    }

    /// The picture of the file as it is now, or `nil` when there is no file or it cannot be read.
    /// - Parameter side: longest side in pixels.
    func image(for item: CaptureItem, side: CGFloat) async -> CGImage? {
        let key = Key(url: item.fileURL, side: side)
        guard let stamp = await stamp(item.fileURL) else {
            entries[key] = nil
            return nil
        }
        if entries[key]?.stamp == stamp { return ready(item, side: side) }
        let job = jobs[key] ?? start(item, side: side, stamp: stamp, key: key)
        job.audience += 1
        return await withTaskCancellationHandler {
            await job.task?.value ?? nil
        } onCancel: {
            Task { @MainActor [weak self] in self?.leave(job, key: key) }
        }
    }

    private func start(_ item: CaptureItem, side: CGFloat, stamp: Date, key: Key) -> Job {
        let job = Job()
        jobs[key] = job
        job.task = Task { [weak self, decode] in
            guard let self, await turn(of: job, key: key) else { return nil }
            let image = await decode(item, side)
            if let image { store(image, stamp: stamp, for: key) }
            if jobs[key] === job { jobs[key] = nil }
            next()
            return image
        }
        return job
    }

    /// The cell went away. Scrolling through thousands of captures must not make a picture of every one of them.
    private func leave(_ job: Job, key: Key) {
        job.audience -= 1
        guard job.audience <= 0, !job.hasStarted, jobs[key] === job else { return }
        jobs[key] = nil
        waiting.removeAll { $0 === job }
        job.turn?.resume(returning: false)
        job.turn = nil
    }

    private func store(_ image: CGImage, stamp: Date, for key: Key) {
        uses += 1
        entries[key] = Entry(image: image, stamp: stamp, use: uses)
        var total = cost
        while entries.count > max(1, limits.count) || (total > limits.cost && entries.count > 1) {
            guard let oldest = entries.min(by: { $0.value.use < $1.value.use }) else { break }
            total -= oldest.value.cost
            entries[oldest.key] = nil
        }
    }

    /// - Returns: false when nobody wants the picture any more.
    private func turn(of job: Job, key: Key) async -> Bool {
        guard jobs[key] === job else { return false }
        if free > 0 {
            free -= 1
            job.hasStarted = true
            return true
        }
        return await withCheckedContinuation { turn in
            job.turn = turn
            waiting.append(job)
        }
    }

    private func next() {
        guard !waiting.isEmpty else { return free += 1 }
        let job = waiting.removeFirst()
        job.hasStarted = true
        job.turn?.resume(returning: true)
        job.turn = nil
    }
}

nonisolated enum ThumbnailDecoder {
    @concurrent static func thumbnail(of item: CaptureItem, side: CGFloat) async -> CGImage? {
        switch item.kind {
        case .recording: return try? await VideoTrimmer().poster(for: item.fileURL, maximumSide: side)
        case .screenshot: return image(at: item.fileURL, side: side)
        }
    }

    /// Reads only as many pixels as needed: a 5K capture never gets decoded in full for a small picture.
    static func image(at url: URL, side: CGFloat) -> CGImage? {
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
