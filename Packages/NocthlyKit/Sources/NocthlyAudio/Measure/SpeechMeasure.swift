import AVFAudio
import Foundation
import NocthlyCore

/// Says something with a voice of macOS, lets an engine hear it as it would hear a meeting, and tells how long its text
/// took. For `nocthly-hear`: the app has no use for it.
package enum SpeechMeasure {
    private enum Failure: Error { case noVoice(String), silence }

    /// How long a meeting is quiet after the last word, so that a pause is measured and not the end of the meeting.
    private static let pause: TimeInterval = 4

    /// - Parameter voice: "Samantha", …, one that `say` knows.
    /// - Returns: one line, also when nothing could be measured.
    package static func line(on id: TranscriptionEngineID, locale: String, voice: String, saying text: String) async -> String {
        let name = "\(id.rawValue) \(locale)"
        guard !id.sendsAudio else { return "\(name): only what runs on this Mac is measured" }
        do {
            let samples = try await speech(text, voice: voice)
            guard let times = HearingTimes(samples, sampleRate: StreamTimeline.sampleRate) else { throw Failure.silence }
            let engine: any TranscriptionEngine = id == .multilingual ? MultilingualTranscriber() : AppleTranscriber(locale: locale, sources: 1)
            let clock = ContinuousClock()
            let download = await engine.isInstalled ? nil : try await clock.measure { try await engine.install { _ in } }
            let loading = try await clock.measure { try await engine.prepare() }
            let heard = try await hear(samples, with: engine, times)
            guard let first = heard.first, let typical = heard.typical else { return "\(name): heard nothing" }
            return "\(name): first text \(seconds(first)) after the voice begins, then \(seconds(typical)) behind it, "
                + "\(heard.settled.map { "final \(seconds($0)) after it ends" } ?? "never final"). "
                + "Loading took \(seconds(loading / .seconds(1)))\(download.map { ", downloading \(seconds($0 / .seconds(1)))" } ?? ""). "
                + "Heard: \(heard.text)"
        } catch {
            return "\(name): not measured, \(error)"
        }
    }

    private static func hear(_ samples: [Float], with engine: any TranscriptionEngine, _ times: HearingTimes) async throws -> HearingTimes {
        let clock = MeetingClock.startingNow()
        let begin = MutexBox<TimeInterval>(0), times = MutexBox(times)
        let (isOver, end) = AsyncStream.makeStream(of: Void.self)
        let recording = Recording(samples: samples, pause: pause, clock: clock, begin: begin) { end.finish() }
        let session = TranscriptionSession(engine: engine, capture: recording, sources: [.others], audioFolder: nil, clock: clock) { update in
            guard case .transcript(let event) = update else { return }
            let now = clock.seconds(atHostTime: MeetingClock.hostTime) - begin.withLock { $0 }
            times.withLock { $0.note(event, at: now) }
        }
        let run = Task {
            defer { end.finish() }
            try await session.run()
        }
        for await _ in isOver {}
        await session.stop()
        try await run.value
        return times.withLock { $0 }
    }

    private static func speech(_ text: String, voice: String) async throws -> [Float] {
        let file = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: file) }
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            let say = Process()
            say.executableURL = URL(filePath: "/usr/bin/say")
            say.arguments = ["-v", voice, "-o", file.path, "--data-format=LEF32@\(Int(StreamTimeline.sampleRate))", text]
            say.standardInput = FileHandle.nullDevice
            say.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try say.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else { throw Failure.noVoice(voice) }
        let audio = try AVAudioFile(forReading: file)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)) else {
            throw Failure.silence
        }
        try audio.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { throw Failure.silence }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    private static func seconds(_ value: TimeInterval) -> String { String(format: "%.2f s", value) }
}

/// Arrives as fast as it was said, and is quiet afterwards.
private struct Recording: AudioCapturing {
    /// 20 ms.
    private static let block = 320

    let samples: [Float]
    let pause: TimeInterval
    let clock: MeetingClock
    /// Where it begins on `clock`.
    let begin: MutexBox<TimeInterval>
    let onEnd: @Sendable () -> Void

    func capture(_ source: AudioSource, into ring: SampleRing, report: @escaping @Sendable (CaptureEvent) -> Void) async throws {
        let rate = StreamTimeline.sampleRate, start = MeetingClock.hostTime, started = ContinuousClock.now
        begin.withLock { $0 = clock.seconds(atHostTime: start) }
        report(.started)
        var position = 0
        while true {
            // A block is there once its last sample was said.
            try await Task.sleep(until: started + .seconds(Double(position + Self.block) / rate), clock: .continuous)
            let time = start + UInt64(Double(position) / rate / clock.secondsPerTick)
            ring.write(frames: Self.block, format: CaptureFormat(sampleRate: rate), hostTime: time) { output, range in
                for (index, frame) in range.enumerated() {
                    output[index] = position + frame < samples.count ? samples[position + frame] : 0
                }
            }
            position += Self.block
            if Double(position - samples.count) / rate > pause { onEnd() }
        }
    }
}
