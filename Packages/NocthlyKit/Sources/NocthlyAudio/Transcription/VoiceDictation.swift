import AppKit
import AVFAudio
import Foundation
import NocthlyCore
import Speech

/// Writes what the person says with Apple's engine on this Mac, whatever engine the meetings use. Only the microphone is
/// heard, and nothing is stored. Works beside a meeting: each has an engine and a view of the microphone of its own.
public final class VoiceDictation: DictationService {
    private let language: @Sendable () -> String
    private let calls: @Sendable () -> AsyncStream<DetectedMeeting?>
    private let current = MutexBox<Turn?>(nil)

    /// - Parameters:
    ///   - language: the one of the meetings, else the one of the app.
    ///   - calls: the running call first and then every change. One that begins needs the microphone more.
    public init(
        language: @escaping @Sendable () -> String, calls: @escaping @Sendable () -> AsyncStream<DetectedMeeting?>
    ) {
        self.language = language
        self.calls = calls
    }

    public func listen(locale: String?, vocabulary: [String]) -> AsyncThrowingStream<DictationUpdate, any Error> {
        AsyncThrowingStream { continuation in
            let turn = Turn(locale: locale ?? language(), vocabulary: vocabulary, calls: calls) { continuation.yield($0) }
            let previous = current.withLock { current in
                defer { current = turn }
                return current
            }
            let task = Task { [current] in
                await previous?.end()
                do {
                    try await turn.run()
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                current.withLock { if $0 === turn { $0 = nil } }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func finish() async { await current.withLock { $0 }?.end() }
}

/// One dictation, from the click to the last word.
private actor Turn {
    /// For the last words, once the microphone closed.
    private static let patience = Duration.seconds(3)

    private let session: TranscriptionSession
    private let locale: String
    private let heard: AsyncStream<TranscriptionUpdate>
    private let sink: AsyncStream<TranscriptionUpdate>.Continuation
    private let calls: @Sendable () -> AsyncStream<DetectedMeeting?>
    private let emit: @Sendable (DictationUpdate) -> Void

    private var listening: Task<Void, any Error>?
    private var isEnding = false
    private var problem: DictationProblem?
    private var text = SpokenText()
    private var patience = DictationPatience()
    private let start = ContinuousClock.now

    init(
        locale: String, vocabulary: [String], calls: @escaping @Sendable () -> AsyncStream<DetectedMeeting?>,
        emit: @escaping @Sendable (DictationUpdate) -> Void
    ) {
        let (heard, sink) = AsyncStream.makeStream(of: TranscriptionUpdate.self)
        self.heard = heard
        self.sink = sink
        self.locale = locale
        self.calls = calls
        self.emit = emit
        session = TranscriptionSession(
            engine: AppleTranscriber(locale: locale, sources: 1), vocabulary: vocabulary, capture: MicrophoneOnly(),
            sources: [.me], audioFolder: nil
        ) { sink.yield($0) }
    }

    func run() async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw DictationProblem.notAllowed }
        try Task.checkCancellation()
        guard !isEnding else { return }
        let listening = Task { [session, sink] in
            defer { sink.finish() }
            try await session.run()
        }
        self.listening = listening
        let watchers = [Task { await self.watchCalls() }, Task { await self.watchClock() }]
        let center = NSWorkspace.shared.notificationCenter
        let sleep = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            Task { await self?.end() }
        }
        defer {
            for watcher in watchers { watcher.cancel() }
            center.removeObserver(sleep)
        }
        try await withTaskCancellationHandler {
            for await update in heard { await take(update) }
            let result = await listening.result
            try Task.checkCancellation()
            if case .failure(let error) = result, !(error is CancellationError) { problem = problem ?? reason(for: error) }
        } onCancel: {
            listening.cancel()
        }
        text.settle()
        if !text.settled.isEmpty { emit(.text(settled: text.settled, volatile: "")) }
        if let problem { throw problem }
    }

    /// Closes the microphone and returns once the last words came.
    func end() async {
        isEnding = true
        guard let listening else { return }
        await session.stop()
        let deadline = Task {
            try await Task.sleep(for: Self.patience)
            listening.cancel()
        }
        _ = await listening.result
        deadline.cancel()
    }

    private func take(_ update: TranscriptionUpdate) async {
        switch update {
        case .preparing(let progress):
            // Without a number there is nothing to download, only a moment to wait.
            if let progress { emit(.preparing(progress: progress)) }
        case .listening:
            patience.hear(at: elapsed, isText: false)
            emit(.listening)
        case .level(_, let level):
            emit(.level(level))
        case .transcript(let event):
            let before = text
            text.hear(event)
            guard text != before else { return }
            patience.hear(at: elapsed, isText: true)
            emit(.text(settled: text.settled, volatile: text.volatile))
        case .warning(let warning):
            // A meeting waits for another microphone. Here the person is looking at the field.
            guard warning != nil, !isEnding else { return }
            problem = .noMicrophone
            isEnding = true
            await session.stop()
        }
    }

    private var elapsed: TimeInterval { (ContinuousClock.now - start) / .seconds(1) }

    private func watchClock() async {
        while (try? await Task.sleep(for: .milliseconds(500))) != nil {
            if patience.isOver(at: elapsed) { return await end() }
        }
    }

    private func watchCalls() async {
        var known: DetectedMeeting??
        for await call in calls() {
            if let call, let known, call != known { return await end() }
            known = call
        }
    }

    private func reason(for error: any Error) -> DictationProblem {
        switch error {
        case let problem as DictationProblem: problem
        case TranscriptionFailure.unsupportedLanguage(let identifier): .language(identifier)
        case TranscriptionFailure.modelUnavailable: .noModel
        case TranscriptionFailure.noAudio: .noMicrophone
        case let error as SFSpeechError where error.code == .insufficientResources: .busy
        default: .stopped
        }
    }
}
