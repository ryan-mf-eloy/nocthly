import Foundation
import NocthlyCore

/// One meeting being transcribed, from the model download to the last word.
actor TranscriptionSession {
    private enum WarningOrigin: Hashable {
        case capture(AudioSource), engine(AudioSource), storage
    }

    /// Takes over from a service on the internet that cannot be reached.
    struct Rescue: Sendable {
        var engine: any TranscriptionEngine
        var from: TranscriptionEngineID
    }

    private struct Source {
        var id: AudioSource
        var ring = SampleRing()
        var pipeline: AudioPipeline
        /// Between the pipeline and the engine, which may not be ready yet or start again.
        let tape = SpeechTape()
        /// Not awaited at the end: Core Audio can block for a minute behind a permission dialog.
        var capture: Task<Void, Never>?
    }

    private let engine: any TranscriptionEngine
    private let rescue: Rescue?
    private let vocabulary: [String]
    private let capture: any AudioCapturing
    /// The first one is opened first.
    private let captured: [AudioSource]
    private let audioFolder: URL?
    /// The meeting starts when the person starts it, also when a model has to be downloaded first.
    private let clock: MeetingClock
    private let emit: @Sendable (TranscriptionUpdate) -> Void
    /// Seconds between the creation of the session and `.listening`, which is zero for everybody else.
    private let listeningOffset: MutexBox<TimeInterval>
    /// Wait before an engine that failed is tried again.
    private let retryDelay: Duration

    private var sources: [AudioSource: Source] = [:]
    private var failed: Set<AudioSource> = []
    private var engineError: (any Error)?
    private var installation: Task<Void, any Error>?
    private var isListening = false
    private var isStopping = false
    /// What is wrong now, oldest first. The last one is on screen.
    private var warnings: [(origin: WarningOrigin, warning: MeetingWarning)] = []
    private var firstAnswer: CheckedContinuation<Void, Never>?
    private var isFirstAnswered = false
    /// The microphone waits to be allowed, so whatever happens to the others is all there is.
    private var isMicrophoneDenied = false

    init(
        engine: any TranscriptionEngine, rescue: Rescue? = nil, vocabulary: [String] = [], capture: any AudioCapturing,
        sources: [AudioSource] = [.me, .others], audioFolder: URL?, clock: MeetingClock = .startingNow(),
        retryDelay: Duration = .seconds(1), emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) {
        self.engine = engine
        self.rescue = rescue
        self.vocabulary = vocabulary
        self.capture = capture
        captured = sources
        self.audioFolder = audioFolder
        self.clock = clock
        self.retryDelay = retryDelay
        let offset = MutexBox<TimeInterval>(0)
        listeningOffset = offset
        self.emit = { update in
            guard case .transcript(var event) = update else { return emit(update) }
            let zero = offset.withLock { $0 }
            event.start = max(0, event.start - zero)
            event.end = max(event.start, event.end - zero)
            emit(.transcript(event))
        }
    }

    /// Returns after `stop()` and throws when nothing can be heard or transcribed.
    func run() async throws {
        guard try await install() else { return }

        for id in captured {
            sources[id] = makeSource(id)
        }
        // Beside the capture: what is said meanwhile waits on the tape.
        let preparation = Task { [engine] in _ = try? await engine.prepare() }
        // While the connection still works. Nobody has to wait for it.
        let rescueInstallation = Task { [rescue] in _ = try? await rescue?.engine.install { _ in } }
        defer { rescueInstallation.cancel() }
        try await withTaskCancellationHandler {
            defer { for source in sources.values { source.capture?.cancel() } }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for source in sources.values {
                    let (pipeline, tape) = (source.pipeline, source.tape)
                    group.addTask { await pipeline.run() }
                    group.addTask {
                        for await chunk in pipeline.chunks { tape.add(chunk) }
                        tape.end()
                    }
                    group.addTask { await self.transcribe(source.id, tape, after: preparation) }
                }
                await startCapture()
                try await group.waitForAll()
            }
        } onCancel: {
            Task { await self.stop() }
        }
        Task { [engine] in
            await preparation.value
            await engine.release()
        }
        try Task.checkCancellation()
        if !isStopping, failed.count == captured.count { throw engineError ?? TranscriptionFailure.noAudio }
    }

    /// Ends the capture. The engines deliver what they still have and `run()` returns.
    func stop() async {
        isStopping = true
        installation?.cancel()
        settleFirst()
        for source in sources.values {
            source.capture?.cancel()
            await source.pipeline.finish()
        }
    }

    // MARK: - Preparation

    /// - Returns: `false` when the person ended the meeting meanwhile.
    private func install() async throws -> Bool {
        guard !isStopping else { return false }
        emit(.preparing(progress: nil))
        let task = Task { [engine, emit] in
            try await engine.install { emit(.preparing(progress: $0)) }
        }
        installation = task
        defer { installation = nil }
        do {
            try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch {
            if isStopping { return false }
            throw error
        }
        return !isStopping
    }

    private func makeSource(_ id: AudioSource) -> Source {
        let ring = SampleRing()
        let pipeline = AudioPipeline(source: id, ring: ring, clock: clock, folder: audioFolder) { [emit] event in
            switch event {
            case .level(let level): emit(.level(id, level))
            case .storageFailed: Task { await self.warnAboutStorage() }
            }
        }
        return Source(id: id, ring: ring, pipeline: pipeline)
    }

    private func warnAboutStorage() {
        warn(MeetingWarning(L("Não foi possível guardar o áudio. A transcrição continua.",
                              "The audio could not be saved. The transcript goes on.")), about: .storage)
    }

    private func warn(_ warning: MeetingWarning?, about origin: WarningOrigin) {
        let shown = warnings.last?.warning
        warnings.removeAll { $0.origin == origin }
        if let warning { warnings.append((origin, warning)) }
        if warnings.last?.warning != shown { emit(.warning(warnings.last?.warning)) }
    }

    // MARK: - Capture

    /// Opens the microphone and, once macOS asked what it had to ask about it, the meeting app: two questions at once
    /// would hide each other.
    private func startCapture() async {
        guard let first = captured.first else { return }
        start(first)
        await withCheckedContinuation { continuation in
            if isFirstAnswered {
                continuation.resume()
            } else {
                firstAnswer = continuation
            }
        }
        guard !isStopping else { return }
        for id in captured.dropFirst() { start(id) }
    }

    private func settleFirst() {
        isFirstAnswered = true
        firstAnswer?.resume()
        firstAnswer = nil
    }

    private func start(_ id: AudioSource) {
        guard let ring = sources[id]?.ring else { return }
        let report: @Sendable (CaptureEvent) -> Void = { event in
            // Read here: what is heard until the task runs already belongs to the meeting.
            let time = MeetingClock.hostTime
            Task { await self.handle(event, from: id, at: time) }
        }
        sources[id]?.capture = Task { [capture] in
            do {
                try await capture.capture(id, into: ring, report: report)
            } catch {
                guard !Task.isCancelled else { return }
                await self.captureFailed(id)
            }
        }
    }

    private func handle(_ event: CaptureEvent, from id: AudioSource, at time: UInt64) async {
        guard !isStopping else { return }
        if id == captured.first { settleFirst() }
        if id == .me { isMicrophoneDenied = event == .microphoneDenied }
        if event == .started, !isListening {
            isListening = true
            listeningOffset.withLock { $0 = clock.seconds(atHostTime: time) }
            emit(.listening)
        }
        if event != .opening { warn(event.warning, about: .capture(id)) }
        if isMicrophoneDenied, failed.contains(.others) { await fail(.me) }
    }

    private func captureFailed(_ id: AudioSource) async {
        let warning = switch id {
        case .me:
            MeetingWarning(L("Não foi possível abrir o microfone. Os outros continuam sendo transcritos.",
                             "The microphone could not be opened. The others are still transcribed."))
        case .others:
            MeetingWarning(
                L("Não foi possível ouvir o áudio do sistema. Só a sua voz é transcrita.",
                  "The system audio could not be heard. Only your voice is transcribed."),
                permission: .systemAudio
            )
        }
        await fail(id, warning)
    }

    /// One source ends; the other goes on. When both are gone, `run()` throws instead of warning.
    private func fail(_ id: AudioSource, _ warning: MeetingWarning? = nil) async {
        guard failed.insert(id).inserted else { return }
        if id == .others, isMicrophoneDenied { await fail(.me) }
        if failed.count < captured.count { warn(warning, about: .capture(id)) }
        if id == captured.first { settleFirst() }
        sources[id]?.capture?.cancel()
        await sources[id]?.pipeline.finish()
    }

    // MARK: - Transcription

    private func transcribe(_ id: AudioSource, _ tape: SpeechTape, after preparation: Task<Void, Never>) async {
        var run = SpeechRun(listener(engine, to: id, tape) { await preparation.value })
        if let rescue {
            run = SpeechRun(
                listener(engine, to: id, tape) {},
                rescue: listener(rescue.engine, to: id, tape) { try await rescue.engine.install { _ in } }
            ) { problem in
                await self.warn(MeetingWarning(problem.handover(from: rescue.from)), about: .engine(id))
            }
        }
        run.retryDelay = retryDelay
        do {
            return try await run.transcribe(tape)
        } catch {
            guard !Task.isCancelled, !isStopping else { return }
            engineError = error
        }
        let message = switch id {
        case .me:
            L("A transcrição da sua voz parou. Os outros continuam.", "Transcribing your voice stopped. The others go on.")
        case .others:
            L("A transcrição dos outros parou. A sua voz continua.", "Transcribing the others stopped. Your voice goes on.")
        }
        await fail(id, MeetingWarning(message))
    }

    private func listener(
        _ engine: any TranscriptionEngine, to id: AudioSource, _ tape: SpeechTape,
        first ready: @escaping @Sendable () async throws -> Void
    ) -> SpeechRun.Engine {
        { [emit, vocabulary] chunks in
            try await ready()
            try await engine.transcribe(chunks, from: id, favouring: vocabulary) { tape.confirm(until: $0) } emit: { update in
                if case .warning(let warning) = update {
                    Task { await self.warn(warning, about: .engine(id)) }
                } else {
                    emit(update)
                }
            }
        }
    }
}
