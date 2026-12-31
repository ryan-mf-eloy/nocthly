import AVFoundation
import Foundation

/// macOS may write system audio and microphone as two separate tracks. Browsers and most chat apps play only the
/// first one, so whoever receives the video would miss half of the conversation.
enum AudioTracks {
    /// Joins the audio tracks into one, without touching the picture. Leaves the file as it was when there is
    /// nothing to join or when something fails: two tracks are better than no recording.
    static func mixDown(_ url: URL) async {
        guard let folder = try? VideoFile.workFolder(for: url) else { return }
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appending(path: "mixed.\(url.pathExtension)", directoryHint: .notDirectory)
        guard (try? await mix(url, to: output, workFolder: folder)) == true else { return }
        _ = try? FileManager.default.replaceItemAt(url, withItemAt: output)
    }

    /// - Returns: whether there was more than one track and `output` holds a complete video.
    static func mix(_ url: URL, to output: URL, workFolder: URL) async throws -> Bool {
        let original = AVURLAsset(url: url)
        let audio = try await original.loadTracks(withMediaType: .audio)
        guard audio.count > 1 else { return false }

        // Separate composition tracks are mixed on export; tracks of a movie may be alternatives to each other.
        let voices = AVMutableComposition()
        for track in audio { try await append(track, to: voices, as: .audio) }
        let mixedURL = workFolder.appending(path: "audio.m4a", directoryHint: .notDirectory)
        try await VideoFile.export(voices, preset: AVAssetExportPresetAppleM4A, to: mixedURL, as: .m4a)

        try await copyTracks([(url, .video), (mixedURL, .audio)], to: output, as: VideoFile.type(of: url))

        let before = try await VideoFile(url: url)
        let after = try await VideoFile(url: output)
        return after.size == before.size && abs(after.duration - before.duration) < 1
    }

    private static func append(_ track: AVAssetTrack, to composition: AVMutableComposition, as type: AVMediaType) async throws {
        let range = try await track.load(.timeRange)
        guard let target = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw CaptureError.unreadableVideo
        }
        try target.insertTimeRange(range, of: track, at: range.start)
    }

    /// Puts the first track of each file into a new one, sample by sample, without decoding anything.
    static func copyTracks(_ sources: [(url: URL, type: AVMediaType)], to output: URL, as type: AVFileType) async throws {
        let writer = try AVAssetWriter(outputURL: output, fileType: type)
        writer.shouldOptimizeForNetworkUse = true
        var copies: [TrackCopy] = []
        for source in sources { copies.append(try await TrackCopy(source.url, source.type, to: writer)) }
        guard writer.startWriting() else { throw writer.error ?? CaptureError.unreadableVideo }
        writer.startSession(atSourceTime: .zero)
        do {
            // In turns: the writer interleaves the tracks and stops taking one that is far ahead of the others.
            while !copies.allSatisfy(\.isFinished) {
                try Task.checkCancellation()
                var didAppend = false
                for copy in copies where try copy.appendWhatFits(to: writer) { didAppend = true }
                if !didAppend { try await Task.sleep(for: .milliseconds(2)) }
            }
        } catch {
            for copy in copies { copy.reader.cancelReading() }
            writer.cancelWriting()
            throw error
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CaptureError.unreadableVideo }
    }
}

private final class TrackCopy {
    let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let input: AVAssetWriterInput
    private(set) var isFinished = false

    init(_ url: URL, _ type: AVMediaType, to writer: AVAssetWriter) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: type).first else { throw CaptureError.unreadableVideo }
        let format = try await track.load(.formatDescriptions).first
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        input = AVAssetWriterInput(mediaType: type, outputSettings: nil, sourceFormatHint: format)
        if type == .video { input.transform = try await track.load(.preferredTransform) }
        guard reader.canAdd(output), writer.canAdd(input) else { throw CaptureError.unreadableVideo }
        reader.add(output)
        writer.add(input)
        guard reader.startReading() else { throw reader.error ?? CaptureError.unreadableVideo }
    }

    /// - Returns: whether anything moved.
    func appendWhatFits(to writer: AVAssetWriter) throws -> Bool {
        var didAppend = false
        while !isFinished, input.isReadyForMoreMediaData {
            guard let sample = output.copyNextSampleBuffer() else {
                guard reader.status == .completed else { throw reader.error ?? CaptureError.unreadableVideo }
                input.markAsFinished()
                isFinished = true
                return true
            }
            guard input.append(sample) else { throw writer.error ?? CaptureError.unreadableVideo }
            didAppend = true
        }
        return didAppend
    }
}
