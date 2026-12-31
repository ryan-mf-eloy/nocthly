import AVFoundation
import CoreGraphics
import Foundation

/// What the app needs to know about a video. Fails when the file holds no picture.
struct VideoFile: Sendable {
    let size: PixelSize
    let duration: TimeInterval

    init(size: PixelSize, duration: TimeInterval) {
        self.size = size
        self.duration = duration
    }

    init(url: URL) async throws {
        do {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptureError.unreadableVideo }
            let naturalSize = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let shown = CGRect(origin: .zero, size: naturalSize).applying(transform)
            size = PixelSize(points: shown.size, scale: 1)
            duration = try await asset.load(.duration).seconds
        } catch {
            throw CaptureError.unreadableVideo
        }
        guard duration.isFinite, duration > 0, size.width > 0, size.height > 0 else { throw CaptureError.unreadableVideo }
    }

    static func type(of url: URL) -> AVFileType {
        switch url.pathExtension.lowercased() {
        case "mov": .mov
        case "m4v": .m4v
        default: .mp4
        }
    }

    /// A folder on the same volume as `url`, so that moving the result into place cannot fail half-way.
    static func workFolder(for url: URL) throws -> URL {
        try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
    }

    /// - Parameter range: `nil` exports everything.
    static func export(
        _ asset: AVAsset, preset: String, range: CMTimeRange? = nil, to url: URL, as type: AVFileType,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw CaptureError.unreadableVideo }
        if let range { session.timeRange = range }
        session.shouldOptimizeForNetworkUse = true
        let states = session.states(updateInterval: 0.2)
        let monitor = progress.map { progress in
            Task {
                for await state in states {
                    if case .exporting(let amount) = state { progress(amount.fractionCompleted) }
                }
            }
        }
        defer { monitor?.cancel() }
        try await session.export(to: url, as: type)
    }
}
