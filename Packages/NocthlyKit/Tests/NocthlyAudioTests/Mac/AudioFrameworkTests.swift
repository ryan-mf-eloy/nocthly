import AVFAudio
import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

private func sine(_ count: Int, rate: Double, from start: Int = 0) -> [Float] {
    (start..<start + count).map { 0.5 * sin(Float(Double($0) * 440 * 2 * .pi / rate)) }
}

private func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "nocthly-audio-\(UUID().uuidString)", directoryHint: .isDirectory)
}

struct SampleConverterTests {
    @Test(arguments: [48_000.0, 44_100, 24_000])
    func resamplesInSmallBlocks(rate: Double) throws {
        let converter = try #require(SampleConverter(from: rate))
        var output: [Float] = []
        for start in stride(from: 0, to: Int(rate), by: 512) {
            output += converter.samples(sine(512, rate: rate, from: start))
        }
        #expect(abs(output.count - 16_000) < 600)
        let level = Loudness.rms(output[4_000..<12_000])
        #expect(abs(level - 0.3535) < 0.02)
        // A click between two blocks would jump further than the tone ever does.
        let steepest = zip(output[4_000..<12_000], output[4_001..<12_001]).map { abs($0 - $1) }.max() ?? 1
        #expect(steepest < 0.12)
    }

    @Test func sameFormatIsPassedThrough() throws {
        let converter = try #require(SampleConverter(from: 16_000))
        #expect(converter.samples([0.1, 0.2]) == [0.1, 0.2])
        #expect(converter.samples([]) == [])
    }

    @Test func convertsToTheAnalyzersIntegers() throws {
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true
        ))
        let converter = try #require(SampleConverter(from: 16_000, to: format))
        let buffer = try #require(converter.buffer(sine(1_600, rate: 16_000)))
        #expect(buffer.format == format)
        #expect(buffer.frameLength == 1_600)
    }
}

struct AudioStorageTests {
    @Test func fileStartsWithTheMeeting() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = try AudioFileWriter(source: "me", folder: folder)
        try writer.write(AudioChunk(samples: sine(8_000, rate: 16_000), start: 2))
        try writer.write(AudioChunk(samples: sine(8_000, rate: 16_000), start: 2.5))
        writer.close()

        let file = try AVAudioFile(forReading: folder.appending(path: "me.m4a"))
        #expect(abs(Double(file.length) / file.processingFormat.sampleRate - 3) < 0.2)
        #expect(file.processingFormat.channelCount == 1)
    }

    @Test func pipelineConvertsMeasuresAndStores() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let clock = MeetingClock.startingNow()
        let ring = SampleRing()
        let levels = MutexBox<[Float]>([])
        let pipeline = AudioPipeline(source: .others, ring: ring, clock: clock, folder: folder) { event in
            if case .level(let level) = event { levels.withLock { $0.append(level) } }
        }
        let tone = sine(24_000, rate: 48_000)
        ring.write(frames: tone.count, format: CaptureFormat(sampleRate: 48_000), hostTime: clock.origin) { output, range in
            for (index, frame) in range.enumerated() { output[index] = tone[frame] }
        }
        await pipeline.finish()

        var chunks: [AudioChunk] = []
        for await chunk in pipeline.chunks { chunks.append(chunk) }
        #expect(chunks.first?.start == 0)
        #expect(abs((chunks.last?.end ?? 0) - 0.5) < 0.05)
        #expect(levels.withLock { $0.first ?? 0 } > 0.8)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "others.m4a").path(percentEncoded: false)))
    }

    @Test func folderThatCannotBeWrittenIsReportedOnce() async {
        let reports = MutexBox(0)
        let pipeline = AudioPipeline(
            source: .me, ring: SampleRing(), clock: .startingNow(), folder: URL(filePath: "/dev/null/meeting")
        ) { event in
            if case .storageFailed = event { reports.withLock { $0 += 1 } }
        }
        await pipeline.finish()
        #expect(reports.withLock { $0 } == 1)
    }
}
