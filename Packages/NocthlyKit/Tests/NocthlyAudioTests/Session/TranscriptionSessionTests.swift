import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

private typealias AudioSource = NocthlyCore.AudioSource
private typealias Report = @Sendable (CaptureEvent) -> Void

private struct Failure: Error {}

/// Plays a script instead of opening devices, and keeps the order in which sources were opened.
private struct FakeCapture: AudioCapturing {
    var script: @Sendable (AudioSource, SampleRing, Report) async throws -> Void
    let opened = MutexBox<[AudioSource]>([])
    let closed = MutexBox<Set<AudioSource>>([])

    func capture(_ source: AudioSource, into ring: SampleRing, report: @escaping Report) async throws {
        opened.withLock { $0.append(source) }
        defer { closed.withLock { _ = $0.insert(source) } }
        try await script(source, ring, report)
    }

    /// A tenth of a second of sound, then nothing until cancelled.
    static var healthy: FakeCapture {
        FakeCapture { _, ring, report in
            report(.started)
            play(into: ring)
            await untilCancelled()
        }
    }

    static func play(into ring: SampleRing) {
        ring.write(
            frames: 1_600, format: CaptureFormat(sampleRate: StreamTimeline.sampleRate),
            hostTime: MeetingClock.startingNow().origin
        ) { output, range in
            for index in 0..<range.count { output[index] = 0.5 }
        }
    }

    static func untilCancelled() async {
        while (try? await Task.sleep(for: .seconds(60))) != nil {}
    }
}

/// Reports a guess when it hears something and one final event at the end.
private struct FakeEngine: TranscriptionEngine {
    var installation: @Sendable () async throws -> Void = {}
    var preparation: @Sendable () async -> Void = {}
    /// Number of times it fails for a source before it works.
    var failures: [AudioSource: Int] = [:]
    var failure: any Error = Failure()
    let calls = MutexBox<[AudioSource: Int]>([:])
    let favoured = MutexBox<[String]>([])

    var isInstalled: Bool { true }

    func install(progress: @escaping @Sendable (Double?) -> Void) async throws {
        progress(0.5)
        try await installation()
    }

    func prepare() async { await preparation() }

    func transcribe(
        _ chunks: AsyncStream<AudioChunk>, from source: AudioSource, favouring vocabulary: [String],
        heard: @escaping @Sendable (TimeInterval) -> Void, emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) async throws {
        favoured.withLock { $0 = vocabulary }
        let call = calls.withLock {
            $0[source, default: 0] += 1
            return $0[source, default: 0]
        }
        if call <= failures[source, default: 0] {
            // It dies while it listens, not before.
            for await chunk in chunks where chunk.samples.contains(where: { $0 != 0 }) { break }
            throw failure
        }

        var start: TimeInterval?
        var end: TimeInterval = 0
        for await chunk in chunks where chunk.samples.contains(where: { $0 != 0 }) {
            start = start ?? chunk.start
            end = chunk.end
            emit(.transcript(TranscriptEvent(source: source, text: "guess", start: chunk.start, end: end, isFinal: false)))
        }
        guard !Task.isCancelled, let start else { return }
        emit(.transcript(TranscriptEvent(source: source, text: "final", start: start, end: end, isFinal: true)))
    }
}

/// A session with its updates and its result.
private struct Meeting {
    let session: TranscriptionSession
    let updates: AsyncStream<TranscriptionUpdate>
    let task: Task<Void, any Error>

    init(
        _ capture: FakeCapture = .healthy, _ engine: FakeEngine = FakeEngine(), rescue: FakeEngine? = nil,
        sources: [AudioSource] = [.me, .others], folder: URL? = nil
    ) {
        let (updates, sink) = AsyncStream.makeStream(of: TranscriptionUpdate.self)
        let session = TranscriptionSession(
            engine: engine, rescue: rescue.map { .init(engine: $0, from: .deepgram) }, vocabulary: ["Aurora"],
            capture: capture, sources: sources, audioFolder: folder, retryDelay: .milliseconds(1)
        ) { sink.yield($0) }
        self.session = session
        self.updates = updates
        task = Task {
            defer { sink.finish() }
            try await session.run()
        }
    }

    /// Everything until the end; `react` sees each update and may stop the session.
    func collect(_ react: (TranscriptionUpdate, [TranscriptionUpdate]) async -> Void) async -> [TranscriptionUpdate] {
        var all: [TranscriptionUpdate] = []
        for await update in updates {
            all.append(update)
            await react(update, all)
        }
        return all
    }
}

private extension [TranscriptionUpdate] {
    var events: [TranscriptEvent] {
        compactMap { if case .transcript(let event) = $0 { event } else { nil } }
    }
    var warnings: [MeetingWarning] {
        compactMap { if case .warning(let warning) = $0 { warning } else { nil } }
    }
    func guesses(_ source: NocthlyCore.AudioSource) -> Int { events.filter { $0.source == source && !$0.isFinal }.count }
}

@Suite(.timeLimit(.minutes(1)))
struct TranscriptionSessionTests {
    @Test func stoppingDeliversTheLastWordsOfBothSources() async throws {
        let capture = FakeCapture.healthy
        let meeting = Meeting(capture)
        let updates = await meeting.collect { _, all in
            if all.guesses(.me) > 0, all.guesses(.others) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value

        let finals = updates.events.filter(\.isFinal)
        #expect(Set(finals.map(\.source)) == [.me, .others])
        #expect(finals.allSatisfy { $0.start >= 0 && $0.start < 30 && $0.end > $0.start })
        #expect(updates.first == .preparing(progress: nil))
        #expect(updates.contains(.preparing(progress: 0.5)))
        #expect(updates.filter { $0 == .listening }.count == 1)
        #expect(updates.contains { if case .level(.me, let level) = $0 { level > 0.5 } else { false } })
        #expect(updates.warnings.isEmpty)
    }

    @Test func macOSAsksAboutOneSourceAtATime() async throws {
        let gate = AsyncStream.makeStream(of: Void.self)
        let capture = FakeCapture { source, ring, report in
            if source == .me { for await _ in gate.stream { break } }
            report(.opening)
            report(.started)
            FakeCapture.play(into: ring)
            await FakeCapture.untilCancelled()
        }
        let meeting = Meeting(capture)
        while capture.opened.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(2)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(capture.opened.withLock { $0 } == [.me])
        gate.continuation.yield()
        _ = await meeting.collect { _, all in
            if all.guesses(.others) > 0 { await meeting.session.stop() }
        }
        #expect(capture.opened.withLock { $0 } == [.me, .others])
    }

    @Test func slowMicrophoneDoesNotHoldTheOthersBack() async throws {
        let capture = FakeCapture { source, ring, report in
            report(.opening)
            if source == .others {
                report(.started)
                FakeCapture.play(into: ring)
            }
            await FakeCapture.untilCancelled()
        }
        let meeting = Meeting(capture)
        let updates = await meeting.collect { _, all in
            if all.guesses(.others) > 0 { await meeting.session.stop() }
        }
        #expect(updates.events.contains { $0.source == .others && $0.isFinal })
    }

    @Test func aMicrophoneAllowedDuringTheMeetingJoinsTheOthers() async throws {
        let allowed = AsyncStream.makeStream(of: Void.self)
        let capture = FakeCapture { source, ring, report in
            if source == .me {
                report(.microphoneDenied)
                for await _ in allowed.stream { break }
            }
            try await FakeCapture.healthy.script(source, ring, report)
        }
        let meeting = Meeting(capture)
        let updates = await meeting.collect { _, all in
            if all.guesses(.others) == 1 { allowed.continuation.yield() }
            if all.guesses(.me) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(updates.warnings.map(\.permission) == [.microphone])
        #expect(updates.last { if case .warning = $0 { true } else { false } } == .warning(nil))
        #expect(updates.firstIndex(of: .listening) ?? .max < updates.firstIndex { [$0].guesses(.me) > 0 } ?? 0)
    }

    @Test func aDeniedMicrophoneAndNoOthersIsNoMeeting() async {
        let meeting = Meeting(FakeCapture { source, _, report in
            guard source == .me else { throw Failure() }
            report(.microphoneDenied)
            await FakeCapture.untilCancelled()
        })
        _ = await meeting.collect { _, _ in }
        await #expect(throws: TranscriptionFailure.noAudio) { try await meeting.task.value }
    }

    @Test func throwsWhenNothingCanBeHeard() async {
        let meeting = Meeting(FakeCapture { _, _, _ in throw Failure() })
        let updates = await meeting.collect { _, _ in }
        await #expect(throws: TranscriptionFailure.noAudio) { try await meeting.task.value }
        #expect(!updates.contains(.listening))
        // The second failure is the error itself, not one more warning.
        #expect(updates.warnings.count == 1)
    }

    @Test func engineThatFailsOnceIsStartedAgain() async throws {
        let engine = FakeEngine(failures: [.me: 1])
        let meeting = Meeting(.healthy, engine)
        let updates = await meeting.collect { _, all in
            if all.guesses(.me) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(engine.calls.withLock { $0[.me] } == 2)
        #expect(updates.warnings.isEmpty)
        #expect(updates.events.contains { $0.source == .me && $0.isFinal })
    }

    @Test func engineThatKeepsFailingEndsOnlyItsSource() async throws {
        let engine = FakeEngine(failures: [.others: .max])
        let capture = FakeCapture.healthy
        let meeting = Meeting(capture, engine)
        let updates = await meeting.collect { _, all in
            if all.guesses(.me) > 0, !all.warnings.isEmpty { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(engine.calls.withLock { $0[.others] } == 3)
        #expect(updates.warnings.count == 1)
        #expect(updates.events.contains { $0.source == .me && $0.isFinal })
    }

    @Test func throwsTheEngineErrorWhenBothSourcesStop() async {
        let meeting = Meeting(.healthy, FakeEngine(failures: [.me: .max, .others: .max]))
        _ = await meeting.collect { _, _ in }
        await #expect(throws: Failure.self) { try await meeting.task.value }
    }

    @Test func anotherLanguageTakesOverAndHearsWhatWasNotUnderstood() async throws {
        let before = FakeEngine(), after = FakeEngine()
        let meeting = Meeting(.healthy, before)
        var hasChanged = false
        let updates = await meeting.collect { _, all in
            guard all.guesses(.me) > 0, all.guesses(.others) > 0 else { return }
            if !hasChanged {
                hasChanged = true
                await #expect(throws: Never.self) { try await meeting.session.change(to: after, rescue: nil) { _ in } }
            }
            // Each source was heard again, from its first word.
            if all.guesses(.me) > 1, all.guesses(.others) > 1 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(before.calls.withLock { $0 } == [.me: 1, .others: 1])
        #expect(after.calls.withLock { $0 } == [.me: 1, .others: 1])
        let finals = updates.events.filter(\.isFinal)
        #expect(finals.count == 2 && Set(finals.map(\.source)) == [.me, .others])
        #expect(finals.allSatisfy { final in updates.events.first { $0.source == final.source }?.start == final.start })
        #expect(updates.warnings.isEmpty && updates.filter { $0 == .listening }.count == 1)
    }

    @Test func aLanguageThatCannotBeUsedChangesNothing() async throws {
        let before = FakeEngine(), after = FakeEngine(installation: { throw TranscriptionFailure.modelUnavailable })
        let meeting = Meeting(.healthy, before, sources: [.me])
        let updates = await meeting.collect { _, all in
            guard all.guesses(.me) == 1 else { return }
            await #expect(throws: TranscriptionFailure.modelUnavailable) {
                try await meeting.session.change(to: after, rescue: nil) { _ in }
            }
            await meeting.session.stop()
        }
        try await meeting.task.value
        #expect(updates.events.filter(\.isFinal).count == 1)
        #expect(before.calls.withLock { $0 } == [.me: 1] && after.calls.withLock { $0.isEmpty })
    }

    @Test func aLanguageChosenDuringTheDownloadIsTheOneThatIsInstalled() async throws {
        let before = FakeEngine(installation: { try await Task.sleep(for: .seconds(60)) }), after = FakeEngine()
        let meeting = Meeting(.healthy, before, sources: [.me])
        var hasChanged = false
        _ = await meeting.collect { update, all in
            if update == .preparing(progress: 0.5), !hasChanged {
                hasChanged = true
                await #expect(throws: Never.self) { try await meeting.session.change(to: after, rescue: nil) { _ in } }
            }
            if all.guesses(.me) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(before.calls.withLock { $0.isEmpty } && after.calls.withLock { $0 } == [.me: 1])
    }

    @Test func stoppingDuringTheDownloadEndsWithoutListening() async throws {
        let capture = FakeCapture.healthy
        let engine = FakeEngine(installation: { try await Task.sleep(for: .seconds(60)) })
        let meeting = Meeting(capture, engine)
        let updates = await meeting.collect { update, _ in
            if update == .preparing(progress: 0.5) { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(!updates.contains(.listening))
        #expect(capture.opened.withLock { $0.isEmpty })
    }

    @Test func whatIsSaidWhileTheEngineLoadsIsNotLost() async throws {
        let loaded = AsyncStream.makeStream(of: Void.self)
        let engine = FakeEngine(preparation: { for await _ in loaded.stream { break } })
        let meeting = Meeting(.healthy, engine)
        let updates = await meeting.collect { update, all in
            // The microphone is already open, and everybody can see that.
            if update == .listening { loaded.continuation.yield() }
            if all.guesses(.me) > 0, all.guesses(.others) > 0 { await meeting.session.stop() }
        }
        #expect(Set(updates.events.filter(\.isFinal).map(\.source)) == [.me, .others])
        #expect(engine.favoured.withLock { $0 } == ["Aurora"])
    }

    @Test func thisMacTakesOverFromAServiceThatDoesNotAnswer() async throws {
        let cloud = FakeEngine(failures: [.me: .max, .others: .max], failure: CloudSpeechProblem.unreachable)
        let mac = FakeEngine()
        let meeting = Meeting(.healthy, cloud, rescue: mac)
        let updates = await meeting.collect { _, all in
            if all.guesses(.me) > 0, all.guesses(.others) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(cloud.calls.withLock { $0 } == [.me: 3, .others: 3])
        // What the service heard and never wrote down is heard again.
        #expect(Set(updates.events.filter(\.isFinal).map(\.source)) == [.me, .others])
        #expect(updates.warnings == [MeetingWarning(CloudSpeechProblem.unreachable.handover(from: .deepgram))])
    }

    @Test func aRefusedKeyIsNotTriedAgain() async throws {
        let cloud = FakeEngine(failures: [.me: .max], failure: CloudSpeechProblem.refusedKey)
        let meeting = Meeting(.healthy, cloud, rescue: FakeEngine(), sources: [.me])
        _ = await meeting.collect { _, all in
            if all.guesses(.me) > 0 { await meeting.session.stop() }
        }
        #expect(cloud.calls.withLock { $0 } == [.me: 1])
    }

    @Test func onlyTheMicrophoneOpensForADictation() async throws {
        let capture = FakeCapture.healthy
        let meeting = Meeting(capture, sources: [.me])
        let updates = await meeting.collect { _, all in
            if all.guesses(.me) > 0 { await meeting.session.stop() }
        }
        try await meeting.task.value
        #expect(capture.opened.withLock { $0 } == [.me])
        #expect(Set(updates.events.map(\.source)) == [.me])
    }

    @Test func aDictationWithoutAMicrophoneIsAnError() async {
        let meeting = Meeting(FakeCapture { _, _, _ in throw Failure() }, sources: [.me])
        _ = await meeting.collect { _, _ in }
        await #expect(throws: TranscriptionFailure.noAudio) { try await meeting.task.value }
    }

    @Test func failedInstallationIsThrown() async {
        let meeting = Meeting(.healthy, FakeEngine(installation: { throw TranscriptionFailure.modelUnavailable }))
        _ = await meeting.collect { _, _ in }
        await #expect(throws: TranscriptionFailure.modelUnavailable) { try await meeting.task.value }
    }

    @Test func cancellingClosesTheDevices() async {
        let capture = FakeCapture.healthy
        let meeting = Meeting(capture)
        _ = await meeting.collect { _, all in
            if all.guesses(.others) > 0 { meeting.task.cancel() }
        }
        await #expect(throws: CancellationError.self) { try await meeting.task.value }
        while capture.closed.withLock({ $0.count }) < 2 { await Task.yield() }
        #expect(capture.closed.withLock { $0 } == [.me, .others])
    }

    @Test func aWarningGoesAwayWhenItsCauseDoes() async throws {
        let capture = FakeCapture { source, ring, report in
            report(.started)
            if source == .others {
                report(.onlySilence)
                report(.started)
            }
            FakeCapture.play(into: ring)
            await FakeCapture.untilCancelled()
        }
        let meeting = Meeting(capture)
        let updates = await meeting.collect { update, _ in
            if update == .warning(nil) { await meeting.session.stop() }
        }
        #expect(updates.warnings == [CaptureEvent.onlySilence.warning])
    }

    @Test func eventsBecomeWarningsForThePerson() async throws {
        let capture = FakeCapture { source, ring, report in
            report(source == .me ? .noInputDevice : .started)
            if source == .others {
                report(.onlySilence)
                FakeCapture.play(into: ring)
            }
            await FakeCapture.untilCancelled()
        }
        let meeting = Meeting(capture)
        let updates = await meeting.collect { _, all in
            if all.guesses(.others) > 0, all.warnings.count == 2 { await meeting.session.stop() }
        }
        #expect(Set(updates.warnings) == Set([CaptureEvent.noInputDevice, .onlySilence].compactMap(\.warning)))
    }
}
