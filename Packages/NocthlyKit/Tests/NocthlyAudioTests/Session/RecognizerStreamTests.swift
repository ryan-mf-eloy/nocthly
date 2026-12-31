import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

private let step = 1_600

/// Says scripted words when the audio of its session reaches them.
private actor FakeRecognizer: StreamingRecognizer {
    /// One script per session.
    private var scripts: [[RecognizedToken]]
    private var heard = 0
    private(set) var resets = 0

    init(_ scripts: [[RecognizedToken]]) { self.scripts = scripts }

    func recognize(_ samples: [Float]) -> [RecognizedToken] {
        heard += samples.count
        let time = Double(heard) / StreamTimeline.sampleRate
        return (scripts.first ?? []).filter { $0.end <= time }
    }

    func finish() -> [RecognizedToken] { scripts.first ?? [] }

    func reset() {
        resets += 1
        heard = 0
        if !scripts.isEmpty { scripts.removeFirst() }
    }
}

/// Knows two speakers who change at a fixed time, `delay` seconds late.
private actor FakeSpeakers: SpeakerTracking {
    struct Failure: Error {}
    let change: TimeInterval
    let delay: TimeInterval
    let failsAt: TimeInterval

    init(change: TimeInterval, delay: TimeInterval, failsAt: TimeInterval = .infinity) {
        self.change = change
        self.delay = delay
        self.failsAt = failsAt
    }

    func add(_ chunk: AudioChunk) throws -> TimeInterval {
        if chunk.end >= failsAt { throw Failure() }
        return chunk.end - delay
    }

    func finish() -> TimeInterval { .infinity }

    func split(_ utterance: Utterance) -> [SpeakerTimeline.Part] {
        [.init(speaker: utterance.start < change ? 0 : 1, utterance: utterance)]
    }

    func forget(before time: TimeInterval) {}
}

struct RecognizerStreamTests {
    private func words(_ text: String, from start: TimeInterval) -> [RecognizedToken] {
        text.split(separator: " ").enumerated().map { index, word in
            RecognizedToken(text: "▁" + word, start: start + Double(index) * 0.5, end: start + Double(index) * 0.5 + 0.4)
        }
    }

    /// Runs `seconds` of audio through a stream, in chunks that do not match its steps.
    private func run(
        _ recognizer: FakeRecognizer, _ speakers: (any SpeakerTracking)? = nil, seconds: Double, from start: TimeInterval = 0,
        heard: @escaping @Sendable (TimeInterval) -> Void = { _ in }
    ) async throws -> [TranscriptionUpdate] {
        let updates = MutexBox<[TranscriptionUpdate]>([])
        var stream = RecognizerStream(
            source: .others, recognizer: recognizer, speakers: speakers, stepLength: step, heard: heard
        ) { update in
            updates.withLock { $0.append(update) }
        }
        var time = start
        while time < start + seconds {
            let chunk = AudioChunk(samples: [Float](repeating: 0, count: 1_120), start: time)
            try await stream.add(chunk)
            time = chunk.end
        }
        try await stream.finish()
        return updates.withLock { $0 }
    }

    private func events(_ updates: [TranscriptionUpdate]) -> [TranscriptEvent] {
        updates.compactMap { if case .transcript(let event) = $0 { event } else { nil } }
    }

    @Test func wordsAppearAsAGuessAndBecomeFinalAfterAPause() async throws {
        let events = events(try await run(FakeRecognizer([words("bom dia", from: 1)]), seconds: 4, from: 20))
        #expect(events.map(\.text) == ["bom", "bom dia", "bom dia"])
        #expect(events.map(\.isFinal) == [false, false, true])
        #expect(events.last?.start == 21)
        #expect(events.last?.speaker == nil)
    }

    @Test func finishingDeliversTheOpenWords() async throws {
        let events = events(try await run(FakeRecognizer([words("até logo pessoal", from: 0.5)]), seconds: 1.5))
        #expect(events.last?.text == "até logo pessoal")
        #expect(events.last?.isFinal == true)
        #expect(events.filter(\.isFinal).count == 1)
    }

    @Test func textStaysAGuessUntilItsSpeakerIsKnown() async throws {
        let recognizer = FakeRecognizer([words("Tudo certo por aqui.", from: 0) + words("Que bom ouvir isso.", from: 3)])
        let events = events(try await run(recognizer, FakeSpeakers(change: 2.5, delay: 2.9), seconds: 10))
        let finals = events.filter(\.isFinal)
        #expect(finals.map(\.text) == ["Tudo certo por aqui.", "Que bom ouvir isso."])
        #expect(Set(finals.compactMap(\.speaker)).count == 2)
        // The first sentence is still a guess while the second one starts, so both show together for a moment.
        #expect(events.contains { !$0.isFinal && $0.text.hasPrefix("Tudo certo por aqui. Que") })
        #expect(events.last?.isFinal == true)
    }

    @Test func onlyWhatWasDeliveredCountsAsHeard() async throws {
        let heard = MutexBox<[TimeInterval]>([])
        _ = try await run(FakeRecognizer([words("bom dia", from: 1)]), seconds: 4) { time in heard.withLock { $0.append(time) } }
        // Not past the first word while the sentence is open, and past the pause once it was delivered.
        #expect(heard.withLock { $0 }.filter { $0 > 0.95 && $0 < 1.05 }.count > 1)
        #expect(heard.withLock { $0.last ?? 0 } > 3)
    }

    @Test func meetingGoesOnWithoutNamesWhenTheDiarizerFails() async throws {
        let recognizer = FakeRecognizer([words("um dois", from: 0) + words("três quatro", from: 5)])
        let updates = try await run(recognizer, FakeSpeakers(change: 9, delay: 0, failsAt: 4), seconds: 8)
        let finals = events(updates).filter(\.isFinal)
        #expect(finals.map(\.text) == ["um dois", "três quatro"])
        #expect(finals.map { $0.speaker == nil } == [false, true])
        #expect(updates.filter { if case .warning = $0 { true } else { false } }.count == 1)
    }

    @Test func longSessionStartsAfreshInAPause() async throws {
        let recognizer = FakeRecognizer([words("primeira parte", from: 1), words("segunda parte", from: 1)])
        let events = events(try await run(recognizer, seconds: 125))
        #expect(await recognizer.resets == 1)
        let finals = events.filter(\.isFinal)
        #expect(finals.map(\.text) == ["primeira parte", "segunda parte"])
        #expect(abs((finals.last?.start ?? 0) - 121) < 0.2)
    }
}
