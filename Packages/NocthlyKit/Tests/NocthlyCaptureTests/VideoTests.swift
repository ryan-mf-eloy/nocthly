import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyCapture

struct TrimRangeTests {
    @Test func rangesAreClampedToTheVideo() throws {
        #expect(try VideoTrimmer.clamped(-3...99, duration: 10) == 0...10)
        #expect(try VideoTrimmer.clamped(2...4, duration: 10) == 2...4)
        #expect(throws: CaptureError.invalidTrimRange) { try VideoTrimmer.clamped(4...4.1, duration: 10) }
        #expect(throws: CaptureError.invalidTrimRange) { try VideoTrimmer.clamped(20...30, duration: 10) }
        #expect(try VideoTrimmer.clamped(0...0.3, duration: 0.3) == 0...0.3)
    }

    @Test func onlyCutsAtTheEndAreCopied() {
        #expect(VideoTrimmer.canCopy(0...5))
        #expect(!VideoTrimmer.canCopy(0.5...5))
    }

    @Test func filmstripIsEvenlySpaced() {
        #expect(VideoTrimmer.filmstripTimes(count: 4, duration: 8) == [1, 3, 5, 7])
        #expect(VideoTrimmer.filmstripTimes(count: 0, duration: 8).isEmpty)
    }
}

/// Each test makes a two second video that goes from black to white, so a frame tells its own time.
struct VideoTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "NocthlyVideoTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let duration = 2.0

    private func brightness(_ image: CGImage) throws -> Double {
        try Pixels(image).luminance(x: image.width / 2, y: image.height / 2) / 255
    }

    @Test func trimmingTheEndCopies() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try await item()
        let result = try await VideoTrimmer().trim(original, to: 0...1)
        #expect(result.fileURL != original.fileURL)
        #expect(result.id != original.id)
        #expect(abs((result.duration ?? 0) - 1) < 0.2)
        #expect(result.pixelWidth == 320 && result.pixelHeight == 240)
        #expect(FileManager.default.fileExists(atPath: original.fileURL.path(percentEncoded: false)))
    }

    @Test func trimmingTheStartLeavesNothingBehind() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try await item()
        let result = try await VideoTrimmer().trim(original, to: 1...2, replacingOriginal: true)
        #expect(result.id == original.id)
        #expect(abs((result.duration ?? 0) - 1) < 0.2)
        let frames = try await VideoTrimmer().filmstrip(for: result.fileURL, count: 3)
        #expect(frames.count == 3)
        #expect(try brightness(try #require(frames.first)) > 0.4)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(files == [original.fileURL.lastPathComponent])
    }

    @Test func posterShowsTheMiddleOfAShortVideo() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let poster = try await VideoTrimmer().poster(for: try await item().fileURL, maximumSide: 160)
        #expect(poster.width == 160 && poster.height == 120)
        #expect(abs(try brightness(poster) - 0.5) < 0.15)
    }

    @Test func aBrokenFileIsReported() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "broken.mp4")
        try Data("not a video".utf8).write(to: url)
        await #expect(throws: CaptureError.unreadableVideo) { try await VideoTrimmer().poster(for: url) }
        let item = CaptureItem(kind: .recording, fileURL: url, pixelWidth: 1, pixelHeight: 1)
        await #expect(throws: CaptureError.unreadableVideo) { try await VideoTrimmer().trim(item, to: 0...1) }
    }

    @Test func separateAudioTracksAreJoined() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let video = try await item().fileURL
        let composition = AVMutableComposition()
        let sources = [(video, AVMediaType.video), (try tone("system", 440), .audio), (try tone("microphone", 880), .audio)]
        for (url, type) in sources {
            let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: type).first)
            let target = try #require(composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid))
            try target.insertTimeRange(try await track.load(.timeRange), of: track, at: .zero)
        }
        let url = folder.appending(path: "two tracks.mp4")
        try await VideoFile.export(composition, preset: AVAssetExportPresetPassthrough, to: url, as: .mp4)
        #expect(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).count == 2)

        await AudioTracks.mixDown(url)
        #expect(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).count == 1)
        let result = try await VideoFile(url: url)
        #expect(result.size == PixelSize(width: 320, height: 240))
        #expect(abs(result.duration - duration) < 0.3)
    }

    // MARK: Fixtures

    private func item() async throws -> CaptureItem {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "recording.mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let frames = Int(duration * 30)
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            let buffer = try frameBuffer(level: UInt8(frame * 255 / (frames - 1)))
            try #require(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return CaptureItem(kind: .recording, fileURL: url, pixelWidth: 320, pixelHeight: 240, duration: duration)
    }

    private func frameBuffer(level: UInt8) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &created)
        let buffer = try #require(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let address = try #require(CVPixelBufferGetBaseAddress(buffer))
        memset(address, Int32(level), CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
        return buffer
    }

    private func tone(_ name: String, _ frequency: Double) throws -> URL {
        let url = folder.appending(path: "\(name).m4a")
        let rate = 48_000.0
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ])
        let length = AVAudioFrameCount(rate * duration)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: length))
        buffer.frameLength = length
        let samples = try #require(buffer.floatChannelData)[0]
        for index in 0..<Int(length) { samples[index] = Float(sin(Double(index) / rate * frequency * 2 * .pi) * 0.3) }
        try file.write(from: buffer)
        file.close()
        return url
    }
}
