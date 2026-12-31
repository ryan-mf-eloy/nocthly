import Foundation
import NocthlyCore

/// One meeting being transcribed, from the model download to the last word.
actor TranscriptionSession {
    private enum WarningOrigin: Hashable {
        case capture(AudioSource), engine(AudioSource), storage
    }

    private struct Source {
        var id: AudioSource
        var ring = SampleRing()
        var pipeline: AudioPipeline
        /// Not awaited at the end: Core Audio can block for a minute behind a permission dialog.
        var capture: Task<Void, Never>?
    }

    /// Starts of an engine for one source before it is given up.
    private static let attempts = 3

    private let engine: any TranscriptionEngine
    private let capture: any AudioCapturing
    private let audioFolder: URL?
    /// The meeting starts when the person starts it, also when a model has to be downloaded first.
    private let clock: MeetingClock
    private let emit: @Sendable (TranscriptionUpdate) -> Void
    /// Seconds between the creation of the session and `.listening`, which is zero for everybody else.
    private let listeningOffset: MutexBox<TimeInterval>
    /// The microphone goes first, but a slow one does not hold the others back for longer than this.
    private let microphoneLead: Duration
    /// Wait before an engine that failed is tried again.
    private let retryDelay: Duration

    private var sources: [AudioSource: Source] = [:]
    private var failed: Set<AudioSource> = []
    private var engineError: (any Error)?
    private var preparation: Task<Void, any Error>?
    private var isListening = false
    private var isStopping = false
    /// What is wrong now, oldest first. The last one is on screen.
    private var warnings: [(origin: WarningOrigin, warning: MeetingWarning)] = []
    private var microphoneReady: CheckedContinuation<Void, Never>?
    private var isMicrophoneSettled = false
    /// The microphone waits to be allowed, so whatever happens to the others is all there is.
    private var isMicrophoneDenied = false

    init(
        engine: any TranscriptionEngine, capture: any AudioCapturing, audioFolder: URL?,
        clock: MeetingClock = .startingNow(), microphoneLead: Duration = .seconds(4), retryDelay: Duration = .seconds(1),
        emit: @escaping @Sendable (TranscriptionUpdate) -> Void
    ) {
        self.engine = engine
        self.capture = capture
        self.audioFolder = audioFolder
        self.clock = clock
        self.microphoneLead = microphoneLead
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
        guard try await prepare() else { return }

        for id in AudioSource.allCases {
            sources[id] = makeSource(id)
        }
        try await withTaskCancellationHandler {
            defer { for source in sources.values { source.capture?.cancel() } }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for source in sources.values {
                    let pipeline = source.pipeline
                    group.addTask { await pipeline.run() }
                    group.addTask { await self.transcribe(source.id, pipeline.chunks) }
                }
                await startCapture()
                try await group.waitForAll()
            }
        } onCancel: {
            Task { await self.stop() }
        }
        try Task.checkCancellation()
        if !isStopping, failed.count == AudioSource.allCases.count { throw engineError ?? TranscriptionFailure.noAudio }
    }

    /// Ends the capture. The engines deliver what they still have and `run()` returns.
    func stop() async {
        isStopping = true
        preparation?.cancel()
        settleMicrophone()
        for source in sources.values {
            source.capture?.cancel()
            await source.pipeline.finish()
        }
    }

    // MARK: - Preparation

    /// - Returns: `false` when the person ended the meeting meanwhile.
    private func prepare() async throws -> Bool {
        guard !isStopping else { return false }
        emit(.preparing(progress: nil))
        let task = Task { [engine, emit] in
            try await engine.prepare { emit(.preparing(progress: $0)) }
        }
        preparation = task
        defer { preparation = nil }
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

    /// Opens the microphone, waits for it and then taps the meeting app. A headset changes its output when its
    /// microphone opens, and a tap made before that would hear nothing.
    private func startCapture() async {
        start(.me)
        await withCheckedContinuation { continuation in
            if isMicrophoneSettled {
                continuation.resume()
            } else {
                microphoneReady = continuation
            }
        }
        guard !isStopping else { return }
        start(.others)
    }

    private func settleMicrophone() {
        isMicrophoneSettled = true
        microphoneReady?.resume()
        microphoneReady = nil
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
        if id == .me {
            isMicrophoneDenied = event == .microphoneDenied
            if event == .opening { limitMicrophoneLead() } else { settleMicrophone() }
        }
        if event == .started, !isListening {
            isListening = true
            listeningOffset.withLock { $0 = clock.seconds(atHostTime: time) }
            emit(.listening)
        }
        if event != .opening { warn(event.warning, about: .capture(id)) }
        if isMicrophoneDenied, failed.contains(.others) { await fail(.me) }
    }

    /// Counts from the moment the microphone is being opened: the permission dialog may take as long as it wants.
    private func limitMicrophoneLead() {
        Task {
            try? await Task.sleep(for: microphoneLead)
            settleMicrophone()
        }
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
        if failed.count < AudioSource.allCases.count { warn(warning, about: .capture(id)) }
        if id == .me { settleMicrophone() }
        sources[id]?.capture?.cancel()
        await sources[id]?.pipeline.finish()
    }

    // MARK: - Transcription

    private func transcribe(_ id: AudioSource, _ chunks: AsyncStream<AudioChunk>) async {
        var failure: (any Error)?
        for attempt in 1...Self.attempts {
            do {
                try await engine.transcribe(chunks, from: id) { [emit] update in
                    if case .warning(let warning) = update {
                        Task { await self.warn(warning, about: .engine(id)) }
                    } else {
                        emit(update)
                    }
                }
                return
            } catch {
                guard !Task.isCancelled, !isStopping else { return }
                failure = error
                if attempt < Self.attempts { try? await Task.sleep(for: retryDelay * attempt) }
            }
        }
        engineError = failure
        let message = switch id {
        case .me:
            L("A transcrição da sua voz parou. Os outros continuam.", "Transcribing your voice stopped. The others go on.")
        case .others:
            L("A transcrição dos outros parou. A sua voz continua.", "Transcribing the others stopped. Your voice goes on.")
        }
        await fail(id, MeetingWarning(message))
    }
}
