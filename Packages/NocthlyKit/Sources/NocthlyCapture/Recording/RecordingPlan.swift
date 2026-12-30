import CoreGraphics
import Foundation
import NocthlyCore

/// Turns the settings and the size of what is recorded into numbers an encoder accepts.
struct RecordingPlan: Hashable, Sendable {
    enum Codec: Hashable, Sendable { case hevc, h264 }

    /// Part of the display to record, in its points. `nil` records everything the filter shows.
    var sourceRect: CGRect?
    var size: PixelSize
    var framesPerSecond: Int
    var codec: Codec

    /// - Parameters:
    ///   - contentSize: what the filter shows, in points.
    ///   - region: part of it, in points from the top left corner.
    init(
        contentSize: CGSize, region: CGRect?, scale: CGFloat, quality: AppSettings.Capture.Quality,
        framesPerSecond: Int, supportsHEVC: Bool
    ) throws {
        if let region {
            let bounds = CGRect(origin: .zero, size: contentSize)
            // Trimming a pixel here keeps the video sharp; scaling to an even size would soften it.
            guard let area = region.pixelAligned(scale: scale, within: bounds, even: true) else { throw CaptureError.emptyRegion }
            sourceRect = area
        }
        let native = PixelSize(points: sourceRect?.size ?? contentSize, scale: scale)
        guard native.width >= 2, native.height >= 2 else { throw CaptureError.emptyRegion }

        codec = supportsHEVC ? .hevc : .h264
        // ScreenCaptureKit chooses the bit rate from the size and the codec, so quality is the size.
        let limit = switch quality {
        case .high: codec == .hevc ? (8192, 4320) : (4096, 2304)
        case .balanced: (2560, 1440)
        case .small: (1280, 720)
        }
        size = native.fitted(longSide: limit.0, shortSide: limit.1).even
        self.framesPerSecond = min(120, max(1, framesPerSecond))
    }
}
