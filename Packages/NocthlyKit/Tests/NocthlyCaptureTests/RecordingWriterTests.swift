import CoreMedia
import CoreVideo
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

/// The real writer with made-up frames. Time passes only in their timestamps.
struct RecordingWriterTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "NocthlyWriter-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func writer(_ slot: RecordingShelf.Slot) throws -> RecordingWriter {
        let plan = try RecordingPlan(
            contentSize: CGSize(width: 320, height: 240), region: nil, scale: 1, quality: .small, framesPerSecond: 10, supportsHEVC: false
        )
        let writer = try RecordingWriter(plan, sounds: [], to: slot.movie)
        try writer.start()
        return writer
    }

    private func frame(at seconds: Double) throws -> CMSampleBuffer {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &created)
        let buffer = try #require(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(try #require(CVPixelBufferGetBaseAddress(buffer)), Int32(seconds * 10) % 255, CVPixelBufferGetBytesPerRow(buffer) * 240)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time(seconds), decodeTimeStamp: .invalid)
        return try CMSampleBuffer(imageBuffer: buffer, formatDescription: CMFormatDescription(imageBuffer: buffer), sampleTiming: timing)
    }

    /// Not zero, as the clock of a stream never is.
    private func time(_ seconds: Double) -> CMTime { CMTime(seconds: 500 + seconds, preferredTimescale: 600) }

    @Test func aScreenThatStandsStillLastsUntilTheEnd() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let slot = try RecordingShelf(folder: folder).add()
        let writer = try writer(slot)
        let first = try frame(at: 0)
        writer.queue.sync { writer.frame(first) }
        #expect(writer.started.current != nil)
        #expect(await writer.finish(at: time(4)))
        let video = try await VideoFile(url: slot.movie)
        #expect(video.size == PixelSize(width: 320, height: 240))
        #expect(abs(video.duration - 4) < 0.2)
    }

    @Test func withoutAFrameThereIsNoVideo() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = try writer(RecordingShelf(folder: folder).add())
        #expect(await !writer.finish(at: time(1)))
    }

    /// The file is taken as it is on the disk in the middle of the recording, which is all a crash leaves.
    @Test func aCrashLeavesAVideo() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let slot = try RecordingShelf(folder: folder.appending(path: "running")).add()
        let writer = try writer(slot)
        for step in 0..<60 {
            let frame = try frame(at: Double(step) / 4)
            writer.queue.sync { writer.frame(frame) }
            // The encoder drops what comes faster than it works, and here everything comes at once.
            try await Task.sleep(for: .milliseconds(10))
        }

        let shelf = RecordingShelf(folder: folder.appending(path: "left"))
        let captures = folder.appending(path: "captures", directoryHint: .isDirectory)
        let service = ScreenCaptureService(files: CaptureFiles(defaultFolder: captures), shelf: shelf)
        var recovered: CaptureItem?
        // The fragments reach the disk in their own time.
        for _ in 0..<300 where recovered == nil {
            let left = shelf.folder.appending(path: "crashed", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: left)
            try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: slot.movie, to: left.appending(path: "recording.mov"))
            if let video = try? await VideoFile(url: left.appending(path: "recording.mov")), video.duration > 4 {
                recovered = await service.recoverRecordings(settings: .init()).first
            } else {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        let item = try #require(recovered)
        #expect(item.pixelWidth == 320 && (item.duration ?? 0) > 4)
        #expect(item.fileURL.deletingLastPathComponent().standardizedFileURL.path == captures.standardizedFileURL.path)
        #expect(try await VideoFile(url: item.fileURL).duration > 4)
        #expect(shelf.abandoned().isEmpty)
        _ = await writer.finish(at: time(15))
    }
}
