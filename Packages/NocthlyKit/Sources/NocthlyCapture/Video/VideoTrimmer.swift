import AVFoundation
import CoreGraphics
import Foundation
import NocthlyCore

/// Cuts the start and the end of a recording, and makes its preview images.
public struct VideoTrimmer: Sendable {
    /// Shortest result, in seconds.
    public static let minimumDuration: TimeInterval = 0.5

    public init() {}

    /// Keeps only `range`, in seconds.
    ///
    /// Cutting just the end copies the video as it is. Cutting the start encodes it again: a copied video would
    /// still carry the frames before the cut, hidden but recoverable, and people trim to remove what should not be seen.
    /// - Parameters:
    ///   - replacingOriginal: false writes a new file next to the original.
    ///   - progress: 0 to 1, from any thread.
    public func trim(
        _ item: CaptureItem, to range: ClosedRange<TimeInterval>, replacingOriginal: Bool = false,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> CaptureItem {
        let source = item.fileURL
        let original = try await VideoFile(url: source)
        let kept = try Self.clamped(range, duration: original.duration)

        let folder: URL
        do { folder = try VideoFile.workFolder(for: source) } catch { throw CaptureError.saveFailed(error.localizedDescription) }
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appending(path: source.lastPathComponent, directoryHint: .notDirectory)
        let video = try await export(source, keeping: kept, to: output, progress: progress)
        try Task.checkCancellation()

        var result = item
        result.duration = video.duration
        result.pixelWidth = video.size.width
        result.pixelHeight = video.size.height
        do {
            if replacingOriginal {
                result.fileURL = try FileManager.default.replaceItemAt(source, withItemAt: output) ?? source
            } else {
                let name = source.deletingPathExtension().lastPathComponent + L(" (cortado)", " (trimmed)")
                let destination = CaptureFiles.unusedURL(
                    named: name, extension: source.pathExtension, in: source.deletingLastPathComponent()
                )
                try FileManager.default.moveItem(at: output, to: destination)
                result.id = UUID()
                result.createdAt = Date()
                result.fileURL = destination
            }
        } catch {
            throw CaptureError.saveFailed(error.localizedDescription)
        }
        return result
    }

    /// A frame that represents the recording, at most `maximumSide` pixels on its longer side.
    public func poster(for url: URL, maximumSide: CGFloat = 960) async throws -> CGImage {
        let duration = try await VideoFile(url: url).duration
        let generator = Self.generator(for: url, maximumSide: maximumSide)
        do {
            // The very first frame is often a window still opening.
            return try await generator.image(at: CMTime(seconds: min(1, duration / 2), preferredTimescale: 600)).image
        } catch {
            try Task.checkCancellation()
            throw CaptureError.unreadableVideo
        }
    }

    /// Evenly spaced frames for the trim bar, in order. Frames that cannot be decoded are left out.
    public func filmstrip(for url: URL, count: Int, maximumSide: CGFloat = 160) async throws -> [CGImage] {
        let duration = try await VideoFile(url: url).duration
        let times = Self.filmstripTimes(count: count, duration: duration)
        var frames: [(time: TimeInterval, image: CGImage)] = []
        for await result in Self.generator(for: url, maximumSide: maximumSide).images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            if case .success(let requested, let image, _) = result { frames.append((requested.seconds, image)) }
        }
        try Task.checkCancellation()
        return frames.sorted { $0.time < $1.time }.map(\.image)
    }

    // MARK: Pure parts

    static func clamped(_ range: ClosedRange<TimeInterval>, duration: TimeInterval) throws -> ClosedRange<TimeInterval> {
        let start = max(0, range.lowerBound)
        let end = min(duration, range.upperBound)
        guard end - start >= min(minimumDuration, duration) - 0.001 else { throw CaptureError.invalidTrimRange }
        return start...end
    }

    /// The middle of `count` equal parts.
    static func filmstripTimes(count: Int, duration: TimeInterval) -> [TimeInterval] {
        guard count > 0, duration > 0 else { return [] }
        return (0..<count).map { duration * (Double($0) + 0.5) / Double(count) }
    }

    static func canCopy(_ range: ClosedRange<TimeInterval>) -> Bool { range.lowerBound < 0.001 }

    // MARK: Export

    private func export(
        _ source: URL, keeping range: ClosedRange<TimeInterval>, to output: URL, progress: (@Sendable (Double) -> Void)?
    ) async throws -> VideoFile {
        let times = CMTimeRange(
            start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
            end: CMTime(seconds: range.upperBound, preferredTimescale: 600)
        )
        let length = range.upperBound - range.lowerBound
        var failure: any Error = CaptureError.unreadableVideo
        let presets = [AVAssetExportPresetHEVCHighestQuality, AVAssetExportPresetHighestQuality]
        for preset in (Self.canCopy(range) ? [AVAssetExportPresetPassthrough] : []) + presets {
            try? FileManager.default.removeItem(at: output)
            do {
                try await VideoFile.export(
                    AVURLAsset(url: source), preset: preset, range: times, to: output, as: VideoFile.type(of: source), progress: progress
                )
                let video = try await VideoFile(url: output)
                if abs(video.duration - length) < 0.5 { return video }
            } catch {
                try Task.checkCancellation()
                failure = error
            }
        }
        throw failure is CaptureError ? failure : CaptureError.saveFailed(failure.localizedDescription)
    }

    private static func generator(for url: URL, maximumSide: CGFloat) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumSide, height: maximumSide)
        return generator
    }
}
