import Foundation
import NocthlyCore

/// A recording that ended without anyone calling `stopRecording`. What was already recorded is kept when possible.
public struct RecordingInterruption: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The stop button of macOS in the menu bar: a choice, not a failure.
        case stoppedFromMenuBar
        /// The window was closed or the display was disconnected.
        case sourceClosed
        case permissionRevoked
        case failed(String)
    }

    public var reason: Reason
    public var item: CaptureItem?

    public init(reason: Reason, item: CaptureItem?) {
        self.reason = reason
        self.item = item
    }

    public var message: String {
        switch reason {
        case .stoppedFromMenuBar: L("Gravação encerrada pela barra de menus.", "Recording stopped from the menu bar.")
        case .sourceClosed: L("A gravação terminou porque a janela ou a tela foi fechada.", "The recording ended because its window or display went away.")
        case .permissionRevoked: L("A gravação terminou porque o macOS retirou a permissão.", "The recording ended because macOS withdrew the permission.")
        case .failed(let detail): L("A gravação foi interrompida: \(detail)", "The recording was interrupted: \(detail)")
        }
    }
}

/// One recording. ScreenCaptureKit is behind `StreamRecording`; tests use a fake.
protocol RecordingEngine: Sendable {
    /// Returns once frames are going to the file.
    func start() async throws
    /// Waits for the recording to end by itself. `nil` once `finish` or `discard` was called.
    func interruption() async -> RecordingInterruption.Reason?
    /// Ends the recording, if it is still running, and waits for a complete file.
    func finish() async throws -> CaptureItem
    /// Ends the recording and deletes what was written.
    func discard() async
}

/// Keeps one recording at a time and its state consistent, whatever order the events come in.
actor RecordingCoordinator {
    typealias MakeEngine = @Sendable (CaptureTarget, AppSettings.Capture) async throws -> any RecordingEngine

    private enum Phase {
        case idle
        case starting(Task<Void, any Error>)
        case recording(any RecordingEngine)
        case finishing(Task<CaptureItem, any Error>)
    }

    private let makeEngine: MakeEngine
    private var phase = Phase.idle
    /// The outcome of a recording that ended by itself, for a `stop()` that was already on its way.
    private var leftover: Result<CaptureItem, any Error>?

    private nonisolated let state = MutexBox<RecordingState>(.idle)
    private nonisolated let states = ChangeBroadcaster<RecordingState>()
    private nonisolated let interruptions = ChangeBroadcaster<RecordingInterruption>()

    init(makeEngine: @escaping MakeEngine) {
        self.makeEngine = makeEngine
    }

    nonisolated func stateStream() -> AsyncStream<RecordingState> {
        states.stream(startingWith: self.state.withLock { $0 })
    }

    nonisolated func interruptionStream() -> AsyncStream<RecordingInterruption> { interruptions.stream() }

    func start(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {
        guard case .idle = phase else { throw CaptureError.alreadyRecording }
        leftover = nil
        let task = Task { try await launch(target, settings: settings) }
        phase = .starting(task)
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// - Returns: the finished recording. Also after it ended by itself, once.
    func stop() async throws -> CaptureItem {
        switch phase {
        case .idle:
            defer { leftover = nil }
            guard let leftover else { throw CaptureError.notRecording }
            return try leftover.get()
        case .starting(let task):
            try await task.value
            return try await stop()
        case .recording(let engine):
            return try await finish(engine, isInterrupted: false).value
        case .finishing(let task):
            defer { leftover = nil }
            return try await task.value
        }
    }

    private func launch(_ target: CaptureTarget, settings: AppSettings.Capture) async throws {
        do {
            let engine = try await makeEngine(target, settings)
            do {
                try Task.checkCancellation()
                try await engine.start()
                try Task.checkCancellation()
            } catch {
                await engine.discard()
                throw error
            }
            phase = .recording(engine)
            publish(.recording(startedAt: Date()))
            Task { [weak self] in
                guard let reason = await engine.interruption() else { return }
                await self?.interrupted(engine, reason)
            }
        } catch {
            phase = .idle
            throw error
        }
    }

    private func finish(_ engine: any RecordingEngine, isInterrupted: Bool) -> Task<CaptureItem, any Error> {
        let task = Task {
            let result: Result<CaptureItem, any Error>
            do { result = .success(try await engine.finish()) } catch { result = .failure(error) }
            if isInterrupted { leftover = result }
            phase = .idle
            publish(.idle)
            return try result.get()
        }
        phase = .finishing(task)
        publish(.finishing)
        return task
    }

    private func interrupted(_ engine: any RecordingEngine, _ reason: RecordingInterruption.Reason) async {
        // Losing the race against `stop()` is fine: that call reports the result.
        guard case .recording = phase else { return }
        let result = await finish(engine, isInterrupted: true).result
        interruptions.send(RecordingInterruption(reason: reason, item: try? result.get()))
    }

    private func publish(_ new: RecordingState) {
        state.withLock { $0 = new }
        states.send(new)
    }
}
