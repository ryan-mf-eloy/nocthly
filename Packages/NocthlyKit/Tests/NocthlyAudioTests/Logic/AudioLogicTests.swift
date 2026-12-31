import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

private let format = CaptureFormat(sampleRate: 48_000)

private func sine(_ amplitude: Float, count: Int, period: Int = 32) -> [Float] {
    (0..<count).map { amplitude * sin(Float($0) * 2 * .pi / Float(period)) }
}

struct SampleRingTests {
    private func write(_ values: [Float], to ring: SampleRing, at time: UInt64 = 0) {
        ring.write(frames: values.count, format: format, hostTime: time) { output, range in
            for (index, frame) in range.enumerated() { output[index] = values[frame] }
        }
    }

    @Test func splitsACallbackIntoSlots() {
        let ring = SampleRing(slotFrames: 4, slotCount: 4)
        write([1, 2, 3, 4, 5, 6], to: ring, at: 7)
        #expect(ring.read() == [
            .init(samples: [1, 2, 3, 4], format: format, hostTime: 7, offset: 0),
            .init(samples: [5, 6], format: format, hostTime: 7, offset: 4),
        ])
        #expect(ring.read().isEmpty)
    }

    @Test func dropsWhatDoesNotFitAndRecovers() {
        let ring = SampleRing(slotFrames: 2, slotCount: 2)
        write([1, 2, 3, 4, 5, 6], to: ring)
        #expect(ring.read().map(\.samples) == [[1, 2], [3, 4]])
        write([7, 8], to: ring)
        #expect(ring.read().map(\.samples) == [[7, 8]])
    }

    @Test func tellsSilenceFromSound() {
        let ring = SampleRing(slotFrames: 4, slotCount: 4)
        #expect(ring.deliveries == 0)
        write([0, 0], to: ring)
        #expect(ring.deliveries == 1)
        #expect(!ring.hasSound)
        write([0, 0.001], to: ring)
        #expect(ring.hasSound)
    }

    @Test func keepsTheOrderBetweenThreads() async {
        let ring = SampleRing(slotFrames: 8, slotCount: 16)
        let writer = Task {
            for number in 0..<20_000 {
                ring.write(frames: 1, format: format, hostTime: UInt64(number)) { output, _ in output[0] = Float(number) }
            }
        }
        var received: [SampleRing.Block] = []
        while ring.deliveries < 20_000 {
            received += ring.read()
            await Task.yield()
        }
        await writer.value
        received += ring.read()
        #expect(!received.isEmpty)
        #expect(received.allSatisfy { UInt64($0.samples[0]) == $0.hostTime })
        #expect(zip(received, received.dropFirst()).allSatisfy { $0.hostTime < $1.hostTime })
    }
}

struct ChannelMixTests {
    private func mix(_ mix: ChannelMix, _ channels: [[Float]?], range: Range<Int>) -> [Float] {
        var output = [Float](repeating: 9, count: range.count)
        let storage = channels.map { channel in
            channel.map { samples in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: samples.count)
                pointer.initialize(from: samples, count: samples.count)
                return pointer
            }
        }
        defer { for pointer in storage { pointer?.deallocate() } }
        output.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            mix.copy(range, channels: channels.count, stride: 1, to: base) { UnsafePointer(storage[$0]) }
        }
        return output
    }

    @Test func averagesStereo() {
        #expect(mix(.average, [[1, 0, 1], [0, 0, 1]], range: 0..<3) == [0.5, 0, 1])
        #expect(mix(.average, [[1, 2, 3]], range: 1..<3) == [2, 3])
    }

    @Test func takesOneMicrophoneOfAnArray() {
        #expect(ChannelMix.microphone(channels: 3) == .first)
        #expect(ChannelMix.microphone(channels: 2) == .average)
        #expect(mix(.first, [[1, 2], [-1, -2], [5, 5]], range: 0..<2) == [1, 2])
    }

    @Test func missingChannelIsSilent() {
        #expect(mix(.average, [nil, [1, 1]], range: 0..<2) == [0.5, 0.5])
    }
}

struct StreamTimelineTests {
    @Test func continuousAudioIsLeftAlone() {
        var timeline = StreamTimeline()
        #expect(timeline.place(1_600, at: 5) == .init())
        #expect(timeline.origin == 5)
        // Jitter of the callback is not a gap.
        #expect(timeline.place(1_600, at: 5.12) == .init())
        #expect(timeline.place(1_600, at: 5.18) == .init())
        #expect(abs((timeline.end ?? 0) - 5.3) < 0.0001)
    }

    @Test func gapBecomesSilence() {
        var timeline = StreamTimeline()
        _ = timeline.place(16_000, at: 0)
        #expect(timeline.place(1_600, at: 3) == .init(silence: 32_000, skipped: 0))
        #expect(abs((timeline.end ?? 0) - 3.1) < 0.0001)
    }

    @Test func audioForATimeAlreadyFilledIsSkipped() {
        var timeline = StreamTimeline()
        _ = timeline.place(16_000, at: 0)
        #expect(timeline.fill(until: 3) == 32_000)
        #expect(timeline.place(16_000, at: 2.25) == .init(silence: 0, skipped: 12_000))
        #expect(timeline.end == 3.25)
        #expect(timeline.place(1_600, at: 0) == .init(silence: 0, skipped: 1_600))
    }

    @Test func nothingToFillBeforeTheFirstAudio() {
        var timeline = StreamTimeline()
        #expect(timeline.fill(until: 60) == 0)
        #expect(timeline.end == nil)
        _ = timeline.place(16_000, at: -0.02)
        #expect(timeline.origin == 0)
        #expect(timeline.fill(until: 1.1) == 0)
    }

    @Test func clockCountsFromTheStart() {
        let clock = MeetingClock(origin: 1_000, secondsPerTick: 0.5)
        #expect(clock.seconds(atHostTime: 1_010) == 5)
        #expect(clock.seconds(atHostTime: 990) == -5)
    }

    @Test func filesAreNeverReplaced() {
        #expect(AudioFileName.next(for: "me", taken: []) == "me.m4a")
        #expect(AudioFileName.next(for: "me", taken: ["me.m4a", "me-2.m4a", "others-3.m4a"]) == "me-3.m4a")
    }
}

struct LoudnessTests {
    @Test func levelSpansSilenceToLoudSpeech() {
        #expect(Loudness.level(rms: 0) == 0)
        #expect(Loudness.level(rms: 1) == 1)
        let quiet = Loudness.level(rms: 0.01), normal = Loudness.level(rms: 0.05)
        #expect(quiet > 0.2 && quiet < normal && normal < 1)
        #expect(abs(Loudness.rms(sine(0.5, count: 320)) - 0.3535) < 0.001)
    }

    @Test func reportsAtMostFifteenTimesPerSecond() {
        var meter = LevelMeter()
        var reports = 0
        for step in 0..<200 {
            let amplitude: Float = step.isMultiple(of: 2) ? 0.5 : 0.01
            if meter.add(sine(amplitude, count: 80), at: Double(step) / 200) != nil { reports += 1 }
        }
        #expect(reports > 5 && reports <= 15)
    }

    @Test func fallsBackToZeroAndThenKeepsQuiet() {
        var meter = LevelMeter()
        let loud = meter.add(sine(0.5, count: 320), at: 0)
        #expect(loud ?? 0 > 0.9)
        var last: Float?
        var reports = 0
        for step in 1...60 {
            if let level = meter.add([Float](repeating: 0, count: 320), at: Double(step) / 10) {
                #expect(level < last ?? 1)
                last = level
                reports += 1
            }
        }
        #expect(last == 0)
        #expect(reports < 30)
    }
}

struct MakeupGainTests {
    /// A 50 Hz-ish tone in the middle of a very quiet room, 40 dB below normal speech.
    private func speech(_ amplitude: Float) -> [Float] {
        sine(0.000_02, count: 8_000) + sine(amplitude, count: 8_000)
    }

    @Test func liftsAVeryQuietVoice() {
        var gain = MakeupGain()
        var samples = speech(0.000_8)
        gain.apply(to: &samples)
        let level = Loudness.decibels(Loudness.rms(samples.suffix(4_000)))
        #expect(abs(level + 28) < 3)
    }

    @Test func leavesANormalVoiceAlone() {
        var gain = MakeupGain()
        var samples = speech(0.1)
        let original = samples
        gain.apply(to: &samples)
        #expect(gain.decibels == 0)
        #expect(zip(samples, original).allSatisfy { abs($0 - $1) < 0.0001 })
    }

    @Test func neverClips() {
        var gain = MakeupGain()
        var quiet = speech(0.000_8)
        gain.apply(to: &quiet)
        var loud = sine(0.9, count: 16_000)
        gain.apply(to: &loud)
        #expect(loud.allSatisfy { abs($0) <= 0.701 })
    }

    @Test func silenceDoesNotMoveTheGain() {
        var gain = MakeupGain()
        var silence = [Float](repeating: 0, count: 16_000)
        gain.apply(to: &silence)
        #expect(gain.decibels == 0)
        #expect(silence.allSatisfy { $0 == 0 })
    }
}

struct TapWatchTests {
    @Test func tenSecondsOfZerosWarnOnce() {
        var watch = SilenceWatch()
        for _ in 0..<9 { #expect(watch.observe(heardSound: false, isAppPlaying: true, elapsed: 1) == .none) }
        #expect(watch.observe(heardSound: false, isAppPlaying: true, elapsed: 1) == .onlySilence)
        #expect(watch.observe(heardSound: false, isAppPlaying: true, elapsed: 60) == .none)
        #expect(watch.observe(heardSound: true, isAppPlaying: true, elapsed: 1) == .soundAfterAll)
        #expect(watch.observe(heardSound: true, isAppPlaying: true, elapsed: 1) == .none)
    }

    @Test func quietAppDoesNotCount() {
        var watch = SilenceWatch()
        #expect(watch.observe(heardSound: false, isAppPlaying: false, elapsed: 60) == .none)
        #expect(watch.observe(heardSound: false, isAppPlaying: true, elapsed: 9) == .none)
    }

    @Test func soundProvesThePermission() {
        var watch = SilenceWatch()
        #expect(watch.observe(heardSound: true, isAppPlaying: true, elapsed: 1) == .none)
        #expect(watch.observe(heardSound: false, isAppPlaying: true, elapsed: 60) == .none)
    }

    @Test func stalledDeviceIsRebuiltThreeTimes() {
        var watch = StallWatch()
        var actions: [StallWatch.Action] = []
        for _ in 0..<40 { actions.append(watch.observe(delivered: false, isAppPlaying: true, elapsed: 1)) }
        #expect(actions.filter { $0 == .rebuild }.count == 3)
        #expect(actions.filter { $0 == .giveUp }.count == 1)
        #expect(actions.firstIndex(of: .rebuild) == 3)
    }

    @Test func deliveryForgivesEarlierStalls() {
        var watch = StallWatch()
        for _ in 0..<12 { _ = watch.observe(delivered: false, isAppPlaying: true, elapsed: 1) }
        #expect(watch.observe(delivered: true, isAppPlaying: true, elapsed: 1) == .none)
        #expect(watch.observe(delivered: false, isAppPlaying: true, elapsed: 4) == .rebuild)
        #expect(watch.observe(delivered: false, isAppPlaying: false, elapsed: 60) == .none)
    }
}

struct RouteSettleTests {
    private func time(until ready: (TimeInterval) -> OutputRoute?) -> TimeInterval {
        var settle = RouteSettle()
        var step = 0
        while !settle.observe(ready(Double(step) / 20), at: Double(step) / 20) { step += 1 }
        return Double(step) / 20
    }

    @Test func speakersAreReadyAtOnce() {
        #expect(time { _ in OutputRoute(device: 1, sampleRate: 48_000, isBluetooth: false) } == 0.2)
    }

    @Test func headsetInCallProfileIsReadyAtOnce() {
        #expect(time { _ in OutputRoute(device: 1, sampleRate: 24_000, isBluetooth: true) } == 0.2)
    }

    @Test func headsetIsGivenTimeToChangeProfile() {
        let changing = time { OutputRoute(device: 1, sampleRate: $0 < 0.8 ? 48_000 : 16_000, isBluetooth: true) }
        #expect(abs(changing - 1) < 0.051)
        #expect(time { _ in OutputRoute(device: 1, sampleRate: 48_000, isBluetooth: true) } == 2)
    }

    @Test func neverWaitsForever() {
        #expect(time { OutputRoute(device: UInt32($0 * 20), sampleRate: 48_000, isBluetooth: false) } == 3)
        #expect(time { _ in nil } == 3)
    }
}

struct SpeechPiecesTests {
    private let rate = Int(StreamTimeline.sampleRate)

    @Test func cutsWhereNobodySpeaks() {
        var pieces = SpeechPieces(), ready: [AudioChunk] = []
        // Somebody speaks without a stop, except in second 290.
        for second in 0..<700 {
            let sound = [Float](repeating: second == 290 ? 0 : 0.5, count: rate)
            ready += pieces.add(sound, at: Double(second))
        }
        ready += pieces.finish()
        #expect(ready.count == 3)
        #expect(ready[0].start == 0)
        #expect((290...291).contains(ready[0].end))
        #expect(ready[1].start == ready[0].end)
        #expect(ready[2].start == ready[1].end)
        #expect(ready.reduce(0) { $0 + $1.samples.count } == 700 * rate)
        #expect(pieces.finish().isEmpty)
    }

    @Test func wordsAfterAGapKeepTheirTime() {
        var pieces = SpeechPieces()
        #expect(pieces.add([0.1, 0.2], at: 5).isEmpty)
        #expect(pieces.add([0.3], at: 5.01).isEmpty)
        #expect(pieces.add([0.4], at: 9) == [AudioChunk(samples: [0.1, 0.2, 0.3], start: 5)])
        #expect(pieces.finish() == [AudioChunk(samples: [0.4], start: 9)])
    }
}
