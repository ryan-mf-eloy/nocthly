import Foundation
import NocthlyCore

/// Listens to the microphone and to the meeting app, and transcribes both.
public final class MeetingTranscriber: TranscriptionFinishing {
    private struct Run {
        var id: UUID
        var session: TranscriptionSession
        var task: Task<Void, Never>
        var engine: TranscriptionEngineID
    }

    /// An engine that is ready before the meeting it is for.
    private struct Warm {
        var id: UUID
        var locale: String
        var kind: TranscriptionEngineID
        var engine: any TranscriptionEngine
    }

    /// Time the engines get to deliver the last words.
    private static let patience = Duration.seconds(12)
    /// How long an engine stays ready once nobody asks for it. The meeting may be just about to begin.
    private static let warmth = Duration.seconds(10)

    private let current = MutexBox<Run?>(nil)
    private let warm = MutexBox<Warm?>(nil)
    private let systemAudio: SystemAudioPermission
    private let secrets: any SecretStore

    /// - Parameters:
    ///   - systemAudio: the same one the rest of the app asks and reads.
    ///   - secrets: where the keys of the services on the internet are.
    public init(systemAudio: SystemAudioPermission, secrets: any SecretStore) {
        self.systemAudio = systemAudio
        self.secrets = secrets
    }

    public func transcribe(_ request: TranscriptionRequest) -> AsyncThrowingStream<TranscriptionUpdate, any Error> {
        AsyncThrowingStream { continuation in
            let ready = warm.withLock { warm in
                defer { warm = nil }
                return warm
            }
            let isReady = ready?.kind == request.engine && ready?.locale == request.locale
            if let ready, !isReady { Task { await ready.engine.release() } }
            let engine = isReady ? ready?.engine : nil
            let session = TranscriptionSession(
                engine: engine ?? makeEngine(request.engine, locale: request.locale),
                rescue: Self.rescue(request.engine, locale: request.locale),
                vocabulary: request.vocabulary, capture: MeetingCapture(app: request.appBundleID, permission: systemAudio),
                audioFolder: request.audioFolder
            ) { continuation.yield($0) }
            let id = UUID()
            let task = Task { [current] in
                do {
                    try await session.run()
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                current.withLock { if $0?.id == id { $0 = nil } }
            }
            current.withLock { $0 = Run(id: id, session: session, task: task, engine: request.engine) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func setLanguage(_ locale: String, progress: @escaping @Sendable (Double?) -> Void) async throws {
        guard let run = current.withLock({ $0 }), run.engine.asksLanguage else { return }
        try await run.session.change(
            to: makeEngine(run.engine, locale: locale), rescue: Self.rescue(run.engine, locale: locale), progress: progress
        )
    }

    private static func rescue(_ id: TranscriptionEngineID, locale: String) -> TranscriptionSession.Rescue? {
        id.sendsAudio ? .init(engine: AppleTranscriber(locale: locale), from: id) : nil
    }

    public func finish() async {
        guard let run = current.withLock({ $0 }) else { return }
        await run.session.stop()
        let deadline = Task {
            try await Task.sleep(for: Self.patience)
            run.task.cancel()
        }
        await run.task.value
        deadline.cancel()
    }

    public func warmUp(_ request: TranscriptionRequest) async {
        let id = UUID()
        let (engine, old) = warm.withLock { warm -> (any TranscriptionEngine, (any TranscriptionEngine)?) in
            if let same = warm, same.kind == request.engine, same.locale == request.locale {
                warm?.id = id
                return (same.engine, nil)
            }
            let old = warm?.engine
            let engine = makeEngine(request.engine, locale: request.locale)
            warm = Warm(id: id, locale: request.locale, kind: request.engine, engine: engine)
            return (engine, old)
        }
        await old?.release()
        // On its own: the meeting may begin while it is still loading, and goes on with it.
        Task {
            // Nothing is downloaded for a meeting that may not happen.
            if await engine.isInstalled { try? await engine.prepare() }
        }
        while (try? await Task.sleep(for: .seconds(3600))) != nil {}
        Task { [warm] in
            try? await Task.sleep(for: Self.warmth)
            let unused = warm.withLock { warm -> (any TranscriptionEngine)? in
                guard warm?.id == id else { return nil }
                defer { warm = nil }
                return warm?.engine
            }
            await unused?.release()
        }
    }

    private func makeEngine(_ id: TranscriptionEngineID, locale: String) -> any TranscriptionEngine {
        if let wire = id.wire {
            return CloudTranscriber(wire: wire, languages: [locale] + Locale.preferredLanguages, secrets: secrets)
        }
        return id == .multilingual ? MultilingualTranscriber() : AppleTranscriber(locale: locale)
    }
}

extension MeetingTranscriber: TranscriptionKeyTesting {
    public func test(_ key: String, for engine: TranscriptionEngineID) async throws {
        try await engine.wire?.test(key: key) { try await SpeechWebSocket.open($0, header: $1) }
    }
}
