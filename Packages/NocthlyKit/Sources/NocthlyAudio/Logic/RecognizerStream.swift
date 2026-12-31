import Foundation
import NocthlyCore

/// A recogniser that reads audio in steps.
protocol StreamingRecognizer: Sendable {
    /// - Returns: every token since the last reset, timed from the first sample after it.
    func recognize(_ samples: [Float]) async throws -> [RecognizedToken]
    /// Reads what is still buffered. Returns every token since the last reset.
    func finish() async throws -> [RecognizedToken]
    func reset() async
}

protocol SpeakerTracking: Sendable {
    /// - Returns: how far the speakers are known.
    func add(_ chunk: AudioChunk) async throws -> TimeInterval
    /// Analyses what is left. Nothing can be added afterwards.
    func finish() async throws -> TimeInterval
    func split(_ utterance: Utterance) async -> [SpeakerTimeline.Part]
    /// Nothing before `time` is asked for again.
    func forget(before time: TimeInterval) async
}

/// One source on its way through the recogniser and, for the others, the diarizer.
struct RecognizerStream {
    /// The recogniser drops punctuation in long sessions, so it starts afresh in a pause after this long.
    private static let sessionLength: TimeInterval = 120
    private static let sessionPause: TimeInterval = 2

    let source: AudioSource
    let recognizer: any StreamingRecognizer
    var speakers: (any SpeakerTracking)?
    let stepLength: Int
    let heard: @Sendable (TimeInterval) -> Void
    let emit: @Sendable (TranscriptionUpdate) -> Void

    private var hasStarted = false
    private var pending = AudioChunk(samples: [], start: 0)
    private var speakersKnownUntil: TimeInterval = 0
    /// Meeting time of the recogniser's first sample since its last reset.
    private var sessionStart: TimeInterval = 0
    private var tokensSeen = 0
    private var lastTokenEnd: TimeInterval = 0
    private var builder = UtteranceBuilder()
    private var queue = UtteranceQueue()
    private var shown = ""

    init(
        source: AudioSource, recognizer: any StreamingRecognizer, speakers: (any SpeakerTracking)?,
        stepLength: Int, heard: @escaping @Sendable (TimeInterval) -> Void = { _ in },
        emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) {
        self.source = source
        self.recognizer = recognizer
        self.speakers = speakers
        self.stepLength = stepLength
        self.heard = heard
        self.emit = emit
    }

    mutating func add(_ chunk: AudioChunk) async throws {
        if !hasStarted {
            hasStarted = true
            pending.start = chunk.start
            sessionStart = chunk.start
        }
        pending.samples += chunk.samples
        while pending.samples.count >= stepLength {
            let step = AudioChunk(samples: Array(pending.samples.prefix(stepLength)), start: pending.start)
            pending = AudioChunk(samples: Array(pending.samples.dropFirst(stepLength)), start: step.end)
            try await process(step)
        }
    }

    mutating func finish() async throws {
        guard hasStarted else { return }
        let rest = pending
        if !rest.samples.isEmpty {
            await track { try await $0.add(rest) }
            _ = try await recognizer.recognize(rest.samples)
        }
        let tokens = try await recognizer.finish()
        await track { try await $0.finish() }
        queue.add(builder.add(newTokens(in: tokens), listenedUntil: rest.end))
        if let last = builder.flush() { queue.add([last]) }
        for utterance in queue.takeAll() { await deliver(utterance) }
    }

    private mutating func process(_ step: AudioChunk) async throws {
        let tokens = try await recognizer.recognize(step.samples)
        queue.add(builder.add(newTokens(in: tokens), listenedUntil: step.end))
        // The words do not wait for whoever said them.
        showOpenText()
        await track { try await $0.add(step) }
        let known = speakers == nil ? .infinity : speakersKnownUntil
        for utterance in queue.take(speakersKnownUntil: known, listenedUntil: step.end) { await deliver(utterance) }
        showOpenText()
        heard(queue.waiting.first?.start ?? builder.openRange?.start ?? step.end)

        if step.end - sessionStart >= Self.sessionLength, step.end - lastTokenEnd >= Self.sessionPause {
            await recognizer.reset()
            sessionStart = step.end
            tokensSeen = 0
        }
    }

    /// The meeting goes on without names when the diarizer fails.
    private mutating func track(_ work: (any SpeakerTracking) async throws -> TimeInterval) async {
        guard let speakers else { return }
        do {
            speakersKnownUntil = try await work(speakers)
        } catch {
            self.speakers = nil
            guard !Task.isCancelled else { return }
            emit(.warning(MeetingWarning(L("Não foi possível separar os falantes. A transcrição continua sem os nomes.",
                                           "Speakers could not be told apart. The transcript goes on without names."))))
        }
    }

    /// Tokens not seen before, on the meeting's clock.
    private mutating func newTokens(in session: [RecognizedToken]) -> [RecognizedToken] {
        let new = session.dropFirst(tokensSeen).map {
            RecognizedToken(text: $0.text, start: sessionStart + $0.start, end: sessionStart + $0.end)
        }
        tokensSeen = session.count
        lastTokenEnd = new.last?.end ?? lastTokenEnd
        return new
    }

    private mutating func deliver(_ utterance: Utterance) async {
        let parts = await speakers?.split(utterance) ?? [SpeakerTimeline.Part(speaker: nil, utterance: utterance)]
        for part in parts {
            let speaker = part.speaker.map { L("Pessoa \($0 + 1)", "Person \($0 + 1)") }
            emit(.transcript(TranscriptEvent(
                source: source, speaker: speaker, text: part.utterance.text,
                start: part.utterance.start, end: part.utterance.end, isFinal: true
            )))
        }
        await speakers?.forget(before: utterance.start)
        shown = ""
    }

    private mutating func showOpenText() {
        let text = (queue.waiting.map(\.text) + [builder.openText]).filter { !$0.isEmpty }.joined(separator: " ")
        guard text != shown else { return }
        shown = text
        let start = queue.waiting.first?.start ?? builder.openRange?.start ?? lastTokenEnd
        emit(.transcript(TranscriptEvent(
            source: source, text: text, start: start, end: max(start, lastTokenEnd), isFinal: false
        )))
    }
}
