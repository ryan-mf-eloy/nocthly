import Foundation
import NocthlyCore
#if canImport(AVFoundation)
import AVFoundation
#endif

/// What is said in an audio or a video, with the time of each line, and some frames of what is seen.
enum RecordingReader {
    struct Frame: Sendable {
        var time: TimeInterval
        var image: ImageAttachment
    }

    static func content(of url: URL, kind: FileAttachment.Kind, speech: (any SpeechReading)?, listening: Turns) async throws -> FileContent {
        let frames = kind == .video ? await frames(of: url) : []
        let duration = await duration(of: url) ?? 0
        let lines = MutexBox<[SpokenLine]>([])
        var failure: (any Error)?
        do {
            guard let speech else { throw FileReadingError.unsupported }
            try await listening.take {
                try await Pace.within(ReadingLimits.listeningTime) {
                    try await speech.listen(to: url, upTo: ReadingLimits.listened) { line in lines.withLock { $0.append(line) } }
                }
            }
        } catch {
            try Task.checkCancellation()
            failure = error
        }
        return try content(lines: lines.withLock { $0 }, frames: frames, isCut: duration > ReadingLimits.listened, failure: failure)
    }

    /// Whatever was understood is worth more than the reason why the rest was not.
    static func content(lines: [SpokenLine], frames: [Frame], isCut: Bool, failure: (any Error)?) throws -> FileContent {
        let spoken = lines.filter { !$0.text.allSatisfy(\.isWhitespace) }
            .map { "[\(clock($0.start))] \($0.text.trimmingCharacters(in: .whitespacesAndNewlines))" }.joined(separator: "\n")
        guard !spoken.isEmpty || !frames.isEmpty else { throw failure ?? FileReadingError.empty }
        var parts: [String] = []
        if !frames.isEmpty {
            parts.append("## Frames\n\n" + frames.enumerated().map { "[image \($0 + 1)] at \(clock($1.time))" }.joined(separator: "\n"))
        }
        if !spoken.isEmpty { parts.append(frames.isEmpty ? spoken : "## What is said\n\n" + spoken) }
        // Without sound there was nothing more to hear.
        let failure = failure as? FileReadingError == .empty ? nil : failure
        return FileContent(
            text: parts.joined(separator: "\n\n"), images: frames.map(\.image), isPartial: isCut || failure != nil,
            mayGetBetter: spoken.isEmpty && isPassing(failure)
        )
    }

    /// Whether another try may hear what this one did not, as when the language is still being downloaded.
    private static func isPassing(_ failure: (any Error)?) -> Bool {
        guard let failure else { return false }
        return switch failure as? FileReadingError {
        case .tooSlow, .damaged, .unsupported: false
        default: true
        }
    }

    /// "1:05" and "2:01:05".
    static func clock(_ time: TimeInterval) -> String {
        let seconds = time.isFinite ? Int(max(0, time)) : 0
        let rest = String(format: "%02d", seconds % 60)
        return seconds < 3600 ? "\(seconds / 60):\(rest)" : "\(seconds / 3600):" + String(format: "%02d", seconds / 60 % 60) + ":\(rest)"
    }

    #if canImport(AVFoundation)
    /// A movie can say that its pictures are in another file or on a server. Those stay closed.
    private static func asset(_ url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
    }

    /// `nil` for the kinds macOS does not open.
    static func duration(of url: URL) async -> TimeInterval? {
        guard let duration = try? await asset(url).load(.duration).seconds, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    /// From the whole length of the video, a few seconds apart in a short one.
    private static func frames(of url: URL) async -> [Frame] {
        guard let duration = await duration(of: url) else { return [] }
        let generator = AVAssetImageGenerator(asset: asset(url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1024, height: 1024)
        // Close to the moment is enough, and much quicker than the exact one.
        let tolerance = CMTime(seconds: min(duration / 20, 5), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let count = min(max(Int(duration / 3), 1), ReadingLimits.pictures)
        let times = (0..<count).map { CMTime(seconds: duration * (Double($0) + 0.5) / Double(count), preferredTimescale: 600) }
        var frames: [Frame] = []
        for await element in generator.images(for: times) {
            guard case .success(_, let picture, let time) = element, let image = PictureReader.encoded(picture) else { continue }
            frames.append(Frame(time: time.seconds, image: image))
        }
        return frames.sorted { $0.time < $1.time }
    }
    #else
    static func duration(of url: URL) async -> TimeInterval? { nil }
    private static func frames(of url: URL) async -> [Frame] { [] }
    #endif
}
