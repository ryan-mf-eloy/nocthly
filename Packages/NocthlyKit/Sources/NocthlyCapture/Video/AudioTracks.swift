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
        do {
            let output = folder.appending(path: "mixed.\(url.pathExtension)", directoryHint: .notDirectory)
            guard try await mix(url, to: output, workFolder: folder) else { return }
            _ = try FileManager.default.replaceItemAt(url, withItemAt: output)
        } catch {
            return
        }
    }

    private static func mix(_ url: URL, to output: URL, workFolder: URL) async throws -> Bool {
        let original = AVURLAsset(url: url)
        let audio = try await original.loadTracks(withMediaType: .audio)
        guard audio.count > 1 else { return false }

        // Separate composition tracks are mixed on export; tracks of a movie may be alternatives to each other.
        let voices = AVMutableComposition()
        for track in audio { try await append(track, to: voices, as: .audio) }
        let mixedURL = workFolder.appending(path: "audio.m4a", directoryHint: .notDirectory)
        try await VideoFile.export(voices, preset: AVAssetExportPresetAppleM4A, to: mixedURL, as: .m4a)

        let result = AVMutableComposition()
        for track in try await original.loadTracks(withMediaType: .video) { try await append(track, to: result, as: .video) }
        let mixed = AVURLAsset(url: mixedURL)
        for track in try await mixed.loadTracks(withMediaType: .audio) { try await append(track, to: result, as: .audio) }
        try await VideoFile.export(result, preset: AVAssetExportPresetPassthrough, to: output, as: VideoFile.type(of: url))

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
}
