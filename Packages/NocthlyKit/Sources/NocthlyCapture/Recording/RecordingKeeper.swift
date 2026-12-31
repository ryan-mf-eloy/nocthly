import AVFoundation
import Foundation
import NocthlyCore

/// Turns a movie that is whole into the video the person gets, in the folder for captures.
struct RecordingKeeper: Sendable {
    let files: CaptureFiles
    /// Arrives when there is no time left for anything but the file.
    let haste: Promise<Void>
    /// Makes an MP4 with one audio track. `nil` when it could not; the movie itself is as good, only less compatible.
    var polish: @Sendable (_ movie: URL, _ folder: URL) async -> URL? = Self.polished
    var examine: @Sendable (URL) async throws -> VideoFile = { try await VideoFile(url: $0) }

    /// The movie stays where it is if nothing takes the video, for the next time the app opens.
    func keep(_ slot: RecordingShelf.Slot, startedAt: Date, settings: AppSettings.Capture) async throws -> CaptureItem {
        let video = try await examine(slot.movie)
        let ready = await hurried(slot) ?? slot.movie
        let url = try await files.keep(
            ready, named: CaptureFiles.baseName(for: .recording, at: startedAt), settings: settings, isUrgent: haste.current != nil
        )
        slot.remove()
        return CaptureItem(
            kind: .recording, fileURL: url, createdAt: startedAt,
            pixelWidth: video.size.width, pixelHeight: video.size.height, duration: video.duration
        )
    }

    private func hurried(_ slot: RecordingShelf.Slot) async -> URL? {
        guard haste.current == nil else { return nil }
        let polishing = Task { [polish] in await polish(slot.movie, slot.folder) }
        let watch = Task { [haste] in if await haste.value() != nil { polishing.cancel() } }
        defer { watch.cancel() }
        return await polishing.value
    }

    @Sendable static func polished(_ movie: URL, in folder: URL) async -> URL? {
        let output = folder.appending(path: "ready.mp4", directoryHint: .notDirectory)
        // Half of one, from a crash at this very point.
        try? FileManager.default.removeItem(at: output)
        do {
            try await VideoFile.export(AVURLAsset(url: movie), preset: AVAssetExportPresetPassthrough, to: output, as: .mp4)
            let before = try await VideoFile(url: movie), after = try await VideoFile(url: output)
            guard before.size == after.size, abs(before.duration - after.duration) < 1 else { return nil }
        } catch { return nil }
        await AudioTracks.mixDown(output)
        return output
    }
}
