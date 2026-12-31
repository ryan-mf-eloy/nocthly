import Foundation
import NocthlyCore

/// Listens to the microphone and to the meeting app, and transcribes both.
public final class MeetingTranscriber: TranscriptionFinishing {
    private struct Run {
        var id: UUID
        var session: TranscriptionSession
        var task: Task<Void, Never>
    }

    /// Time the engines get to deliver the last words.
    private static let patience = Duration.seconds(12)

    private let current = MutexBox<Run?>(nil)
    private let systemAudio: SystemAudioPermission

    /// - Parameter systemAudio: the same one the rest of the app asks and reads.
    public init(systemAudio: SystemAudioPermission) { self.systemAudio = systemAudio }

    public func transcribe(_ request: TranscriptionRequest) -> AsyncThrowingStream<TranscriptionUpdate, any Error> {
        AsyncThrowingStream { continuation in
            let engine: any TranscriptionEngine = switch request.engine {
            case .apple, .deepgram, .elevenLabs: AppleTranscriber(locale: request.locale, vocabulary: request.vocabulary)
            case .multilingual: MultilingualTranscriber(vocabulary: request.vocabulary)
            }
            let session = TranscriptionSession(
                engine: engine, capture: MeetingCapture(app: request.appBundleID, permission: systemAudio),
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
            current.withLock { $0 = Run(id: id, session: session, task: task) }
            continuation.onTermination = { _ in task.cancel() }
        }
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
}
