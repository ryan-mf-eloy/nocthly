import Foundation
import NocthlyCore
import Testing

/// The other side of a connection: answers with a script once it heard enough.
private final class FakeLine: SpeechSocket {
    enum Step: Sendable {
        case say(String)
        case close
        case lose
    }

    struct State {
        var script: [(after: Int, step: Step)]
        /// Once it was asked for the last words.
        var goodbye: [Step]
        var samples = 0
        var sent: [SpeechWireMessage] = []
        var isClosed = false
        var pings = 0
    }

    let state: MutexBox<State>
    let answersPings: Bool
    private let answers: AsyncStream<Step>
    private let sink: AsyncStream<Step>.Continuation

    /// - Parameter script: what it says after hearing so many tenths of a second.
    init(_ script: [(after: Int, step: Step)] = [], goodbye: [Step] = [.close], answersPings: Bool = true) {
        state = MutexBox(State(script: script, goodbye: goodbye))
        self.answersPings = answersPings
        (answers, sink) = AsyncStream.makeStream(of: Step.self)
    }

    func send(_ message: SpeechWireMessage) async throws {
        let steps = state.withLock { state -> [Step] in
            state.sent.append(message)
            guard case .data(let data) = message else { return state.goodbye }
            state.samples += data.count / 2
            let due = state.script.filter { $0.after * 1_600 <= state.samples }
            state.script.removeFirst(due.count)
            return due.map(\.step)
        }
        for step in steps { sink.yield(step) }
    }

    func receive() async throws -> String? {
        for await step in answers {
            switch step {
            case .say(let text): return text
            case .close: return nil
            case .lose: throw URLError(.networkConnectionLost)
            }
        }
        return nil
    }

    func ping(_ answered: @escaping @Sendable () -> Void) {
        state.withLock { $0.pings += 1 }
        if answersPings { answered() }
    }

    func close() {
        state.withLock { $0.isClosed = true }
        sink.finish()
    }

    var tenthsHeard: Int { state.withLock { $0.samples } / 1_600 }
    var isClosed: Bool { state.withLock { $0.isClosed } }
}

/// Hands out one line per connection, or fails.
private final class FakeService: Sendable {
    let lines: MutexBox<[Result<FakeLine, CloudSpeechProblem>]>
    let calls = MutexBox(0)
    let keys = MutexBox<[String]>([])

    init(_ lines: [Result<FakeLine, CloudSpeechProblem>]) { self.lines = MutexBox(lines) }

    var opening: SpeechSocketOpening {
        { [self] _, header in
            calls.withLock { $0 += 1 }
            keys.withLock { $0.append(header.value) }
            return try lines.withLock { $0.isEmpty ? .failure(.unreachable) : $0.removeFirst() }.get()
        }
    }
}

private func result(_ text: String, from: Double, for duration: Double, isFinal: Bool) -> FakeLine.Step {
    let words = text.isEmpty ? "" : #"{"word":"w","start":\#(from),"end":\#(from + duration),"confidence":1}"#
    return .say(#"{"type":"Results","start":\#(from),"duration":\#(duration),"is_final":\#(isFinal),"channel":{"alternatives":[{"transcript":"\#(text)","words":[\#(words)]}]}}"#)
}

private func tenth(_ index: Int) -> AudioChunk { AudioChunk(samples: [Float](repeating: 0.1, count: 1_600), start: 10 + Double(index) / 10) }

/// Everything a source said and everything that was confirmed.
private final class Notes: Sendable {
    let events = MutexBox<[TranscriptEvent]>([])
    let heard = MutexBox<[TimeInterval]>([])
    var settled: [String] { events.withLock { $0.filter(\.isFinal).map(\.text) } }
    var last: TranscriptEvent? { events.withLock { $0.last } }
}

/// Never looks at the clock unless the test wants it.
private var unhurried: SpeechConversation.Patience {
    var patience = SpeechConversation.Patience()
    patience.toOpen = .seconds(60)
    patience.pulse = .seconds(60)
    patience.toFinish = .seconds(60)
    patience.afterLastWords = .seconds(60)
    return patience
}

private func talk(
    _ wire: any SpeechWire = DeepgramWire(), to service: FakeService, tape: SpeechTape, _ notes: Notes,
    patience: SpeechConversation.Patience = unhurried
) async throws {
    let conversation = SpeechConversation(with: wire, about: .others, patience: patience, heard: { time in
        notes.heard.withLock { $0.append(time) }
        tape.confirm(until: time)
    }, emit: { event in notes.events.withLock { $0.append(event) } })
    try await conversation.run(
        tape.play(), session: SpeechWireSession(languages: ["pt-BR"]), key: "secret", opening: service.opening
    )
}

private func recorded(_ tenths: Int) -> SpeechTape {
    let tape = SpeechTape()
    for index in 0..<tenths { tape.add(tenth(index)) }
    tape.end()
    return tape
}

@Suite(.timeLimit(.minutes(1)))
struct SpeechConversationTests {
    @Test func guessesBecomeFinalWordsOnTheClockOfTheMeeting() async throws {
        let line = FakeLine([
            (5, result("bom", from: 0.1, for: 0.4, isFinal: false)), (8, result("bom dia", from: 0.1, for: 0.7, isFinal: false)),
            (12, result("Bom dia.", from: 0.1, for: 0.8, isFinal: true)),
        ], goodbye: [result("Tchau.", from: 1.5, for: 0.4, isFinal: true), .say(Recorded.deepgramGoodbye)])
        let notes = Notes(), service = FakeService([.success(line)])
        try await talk(to: service, tape: recorded(20), notes)
        #expect(notes.events.withLock { $0.map(\.text) } == ["bom", "bom dia", "Bom dia.", "Tchau."])
        #expect(notes.settled == ["Bom dia.", "Tchau."])
        let first = notes.events.withLock { $0[2] }
        #expect(first.source == .others && abs(first.start - 10.1) < 0.001 && abs(first.end - 10.9) < 0.001)
        #expect(line.tenthsHeard == 20)
        #expect(line.isClosed)
        #expect(service.keys.withLock { $0 } == ["Token secret"])
    }

    @Test func nothingIsOpenedBeforeThereIsSound() async throws {
        let service = FakeService([]), tape = SpeechTape()
        tape.end()
        try await talk(to: service, tape: tape, Notes())
        #expect(service.calls.withLock { $0 } == 0)
    }

    @Test func wordsThatNeverSettledAreKept() async throws {
        let line = FakeLine([(5, result("não deu tempo", from: 0, for: 0.5, isFinal: false))])
        let notes = Notes()
        try await talk(to: FakeService([.success(line)]), tape: recorded(6), notes)
        #expect(notes.settled == ["não deu tempo"])
    }

    @Test func aServiceThatNeverSaysGoodbyeIsNotWaitedForForever() async throws {
        var patience = unhurried
        patience.toFinish = .milliseconds(20)
        let line = FakeLine([(5, result("fim", from: 0, for: 0.5, isFinal: false))], goodbye: [])
        let notes = Notes()
        try await talk(to: FakeService([.success(line)]), tape: recorded(6), notes, patience: patience)
        #expect(notes.settled == ["fim"])
    }

    @Test func elevenLabsHearsOnlyOnceItIsReady() async throws {
        // Its audio is text, so this line answers everything at the farewell.
        var patience = unhurried
        patience.afterLastWords = .milliseconds(20)
        let line = ReadyLine()
        let notes = Notes(), tape = recorded(10)
        let conversation = SpeechConversation(with: ElevenLabsWire(), about: .me, patience: patience, heard: { _ in }) { event in
            notes.events.withLock { $0.append(event) }
        }
        try await conversation.run(tape.play(), session: SpeechWireSession(languages: ["pt"]), key: "secret") { _, _ in line }
        #expect(notes.settled == ["Hello there."])
        #expect(line.wasAskedTooEarly.withLock { $0 } == false)
        #expect(notes.last.map { abs($0.start - 10.5) < 0.001 && $0.source == .me } == true)
    }

    @Test func aLostConnectionIsAnError() async {
        let line = FakeLine([(3, .lose)])
        await #expect(throws: CloudSpeechProblem.unreachable) {
            try await talk(to: FakeService([.success(line)]), tape: recorded(5), Notes())
        }
        #expect(line.isClosed)
    }

    @Test func aConnectionLostBeforeTheLastWordsIsAnErrorToo() async {
        let line = FakeLine(goodbye: [.lose])
        await #expect(throws: CloudSpeechProblem.unreachable) {
            try await talk(to: FakeService([.success(line)]), tape: recorded(5), Notes())
        }
    }

    @Test func aConnectionThatGoesQuietIsAnError() async {
        var patience = unhurried
        patience.pulse = .milliseconds(5)
        let line = FakeLine(answersPings: false)
        let tape = SpeechTape()
        tape.add(tenth(0))
        await #expect(throws: CloudSpeechProblem.unreachable) {
            try await talk(to: FakeService([.success(line)]), tape: tape, Notes(), patience: patience)
        }
        #expect(line.state.withLock { $0.pings } == patience.missedPulses)
    }

    @Test func aServiceThatDoesNotOpenIsAnError() async {
        var patience = unhurried
        patience.toOpen = .milliseconds(5)
        let conversation = SpeechConversation(with: DeepgramWire(), about: .me, patience: patience, heard: { _ in }, emit: { _ in })
        await #expect(throws: CloudSpeechProblem.unreachable) {
            try await conversation.run(recorded(2).play(), session: SpeechWireSession(languages: ["en"]), key: "k") { _, _ in
                try await Task.sleep(for: .seconds(60))
                return FakeLine()
            }
        }
    }

    @Test func aKeyTestDoesNotHang() async {
        await #expect(throws: CloudSpeechProblem.unreachable) {
            try await ElevenLabsWire().test(key: "k", within: .milliseconds(5)) { _, _ in FakeLine() }
        }
    }

    @Test func aKeyIsTestedWithoutAnySound() async throws {
        let line = FakeLine()
        try await DeepgramWire().test(key: "k", opening: FakeService([.success(line)]).opening)
        #expect(line.state.withLock { $0.sent.isEmpty } && line.isClosed)
        try await ElevenLabsWire().test(key: "k") { _, _ in ReadyLine() }
        await #expect(throws: CloudSpeechProblem.refusedKey) {
            try await DeepgramWire().test(key: "k", opening: FakeService([.failure(.refusedKey)]).opening)
        }
    }
}

/// ElevenLabs: greets, takes audio as text and answers the farewell.
private final class ReadyLine: SpeechSocket {
    let wasAskedTooEarly = MutexBox(false)
    private let isGreeted = MutexBox(false)
    private let answers: AsyncStream<String>
    private let sink: AsyncStream<String>.Continuation

    init() {
        (answers, sink) = AsyncStream.makeStream(of: String.self)
        sink.yield(Recorded.elevenLabsStart)
    }

    func send(_ message: SpeechWireMessage) async throws {
        if !isGreeted.withLock({ $0 }) { wasAskedTooEarly.withLock { $0 = true } }
        if [message] == ElevenLabsWire().farewell { sink.yield(Recorded.elevenLabsFinal) }
    }

    func receive() async throws -> String? {
        for await answer in answers {
            isGreeted.withLock { $0 = true }
            return answer
        }
        return nil
    }

    func ping(_ answered: @escaping @Sendable () -> Void) { answered() }
    func close() { sink.finish() }
}

@Suite(.timeLimit(.minutes(1)))
struct SpeechRunTests {
    /// This Mac's engine: writes down which tenths it heard.
    private func mac(_ heard: MutexBox<[Int]>) -> SpeechRun.Engine {
        { chunks in
            for await chunk in chunks { heard.withLock { $0.append(Int(((chunk.start - 10) * 10).rounded())) } }
        }
    }

    private func run(_ service: FakeService, _ tape: SpeechTape, _ notes: Notes, rescue: MutexBox<[Int]>, moved: MutexBox<[CloudSpeechProblem]>) async throws {
        var run = SpeechRun({ _ in try await talk(to: service, tape: tape, notes) }, rescue: mac(rescue)) { problem in
            moved.withLock { $0.append(problem) }
        }
        run.retryDelay = .milliseconds(1)
        try await run.transcribe(tape)
    }

    @Test func aBrokenConnectionIsOpenedAgainAndHearsWhatWasMissing() async throws {
        let first = FakeLine([(10, result("Um.", from: 0, for: 0.8, isFinal: true)), (12, .lose)])
        let second = FakeLine([(5, result("Dois.", from: 0, for: 0.5, isFinal: true))])
        // The meeting goes on until the second connection has heard.
        let tape = SpeechTape(), notes = Notes(), rescue = MutexBox<[Int]>([]), moved = MutexBox<[CloudSpeechProblem]>([])
        for index in 0..<20 { tape.add(tenth(index)) }
        let ending = Task {
            while !notes.settled.contains("Dois.") { try await Task.sleep(for: .milliseconds(2)) }
            tape.end()
        }
        try await run(FakeService([.success(first), .success(second)]), tape, notes, rescue: rescue, moved: moved)
        try await ending.value
        #expect(notes.settled == ["Um.", "Dois."])
        // Everything after the first final words, at the time it was said.
        #expect(second.tenthsHeard == 12)
        #expect(notes.last.map { abs($0.start - 10.8) < 0.001 } == true)
        #expect(rescue.withLock { $0.isEmpty } && moved.withLock { $0.isEmpty })
    }

    @Test func thisMacTakesOverWithEverythingThatWasNotUnderstood() async throws {
        let line = FakeLine([(10, result("Um.", from: 0, for: 0.8, isFinal: true)), (12, .lose)])
        let service = FakeService([.success(line)]), tape = SpeechTape(), rescue = MutexBox<[Int]>([])
        let moved = MutexBox<[CloudSpeechProblem]>([]), notes = Notes()
        for index in 0..<20 { tape.add(tenth(index)) }
        let ending = Task {
            while rescue.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(2)) }
            tape.add(tenth(20))
            tape.end()
        }
        try await run(service, tape, notes, rescue: rescue, moved: moved)
        try await ending.value
        #expect(service.calls.withLock { $0 } == 3)
        #expect(moved.withLock { $0 } == [.unreachable])
        #expect(rescue.withLock { $0 } == Array(8...20))
    }

    @Test func aRefusedKeyIsNotTriedAgain() async throws {
        let service = FakeService([.failure(.refusedKey)]), rescue = MutexBox<[Int]>([]), moved = MutexBox<[CloudSpeechProblem]>([])
        try await run(service, recorded(3), Notes(), rescue: rescue, moved: moved)
        #expect(service.calls.withLock { $0 } == 1)
        #expect(moved.withLock { $0 } == [.refusedKey])
        #expect(rescue.withLock { $0 } == [0, 1, 2])
    }

    @Test func anEngineOfThisMacIsTriedAgainAndThenGivenUp() async throws {
        struct Failure: Error {}
        let calls = MutexBox(0), tape = SpeechTape()
        tape.add(tenth(0))
        var run = SpeechRun { _ in
            calls.withLock { $0 += 1 }
            throw Failure()
        }
        run.retryDelay = .milliseconds(1)
        await #expect(throws: Failure.self) { try await run.transcribe(tape) }
        #expect(calls.withLock { $0 } == 3)

        calls.withLock { $0 = 0 }
        var once = SpeechRun { chunks in
            guard calls.withLock({ $0 += 1; return $0 }) > 1 else { throw Failure() }
            for await _ in chunks { tape.end() }
        }
        once.retryDelay = .milliseconds(1)
        try await once.transcribe(tape)
        #expect(calls.withLock { $0 } == 2)
    }
}
