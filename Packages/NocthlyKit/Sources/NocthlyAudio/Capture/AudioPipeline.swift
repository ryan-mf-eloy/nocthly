import AVFAudio
import Foundation
import NocthlyCore

/// Turns the captured blocks of one source into chunks on the meeting's clock, and measures and stores them on the way.
actor AudioPipeline {
    enum Event: Sendable { case level(Float), storageFailed }

    /// Every word waits for half of it on average. The audio thread cannot wake anybody, so somebody has to look.
    private static let interval = Duration.milliseconds(40)
    /// How late captured audio may arrive before its place is filled with silence.
    private static let lateness: TimeInterval = 0.4

    /// Ends after `finish()`.
    nonisolated let chunks: AsyncStream<AudioChunk>
    private let continuation: AsyncStream<AudioChunk>.Continuation

    private let ring: SampleRing
    private let clock: MeetingClock
    private let report: @Sendable (Event) -> Void
    private let file: AudioFileWriter?

    private var timeline = StreamTimeline()
    private var meter = LevelMeter()
    private var gain = MakeupGain()
    private var converter: (format: CaptureFormat, value: SampleConverter?)?
    private var canStore = true
    private var isFinished = false

    /// - Parameter folder: where to keep the audio; `nil` discards it.
    init(
        source: AudioSource, ring: SampleRing, clock: MeetingClock, folder: URL?,
        report: @escaping @Sendable (Event) -> Void
    ) {
        (chunks, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
        self.ring = ring
        self.clock = clock
        self.report = report
        do {
            file = try folder.map { try AudioFileWriter(source: source.rawValue, folder: $0) }
        } catch {
            file = nil
            report(.storageFailed)
        }
    }

    /// Works until `finish()` or cancellation.
    func run() async {
        while !isFinished, (try? await Task.sleep(for: Self.interval)) != nil { drain() }
        finish()
    }

    /// Delivers what is left and ends the chunks.
    func finish() {
        guard !isFinished else { return }
        drain()
        isFinished = true
        continuation.finish()
        file?.close()
    }

    private func drain() {
        guard !isFinished else { return }
        let start = timeline.end
        var samples: [Float] = []
        for block in ring.read() { samples += place(block) }

        let now = clock.seconds(atHostTime: mach_absolute_time())
        samples += [Float](repeating: 0, count: timeline.fill(until: now - Self.lateness))
        guard !samples.isEmpty, let start = start ?? timeline.origin else { return }

        if let level = meter.add(samples, at: now) { report(.level(level)) }
        let chunk = AudioChunk(samples: samples, start: start)
        store(chunk)
        continuation.yield(chunk)
    }

    private func place(_ block: SampleRing.Block) -> [Float] {
        if converter?.format != block.format {
            converter = (block.format, SampleConverter(from: block.format.sampleRate))
        }
        guard var samples = converter?.value?.samples(block.samples), !samples.isEmpty else { return [] }
        if block.format.isRawArray { gain.apply(to: &samples) }
        let time = clock.seconds(atHostTime: block.hostTime) + Double(block.offset) / block.format.sampleRate
        let placement = timeline.place(samples.count, at: time)
        return [Float](repeating: 0, count: placement.silence) + samples.dropFirst(placement.skipped)
    }

    private func store(_ chunk: AudioChunk) {
        guard canStore, let file else { return }
        do {
            try file.write(chunk)
        } catch {
            canStore = false
            report(.storageFailed)
        }
    }
}
