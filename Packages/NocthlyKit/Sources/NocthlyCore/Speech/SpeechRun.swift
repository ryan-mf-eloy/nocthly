import Foundation

/// Keeps one source being transcribed, whatever happens to the engine that does it.
public struct SpeechRun: Sendable {
    /// Transcribes until the stream ends and delivered its last words.
    public typealias Engine = @Sendable (AsyncStream<AudioChunk>) async throws -> Void

    /// Starts of an engine in a row, without anything understood in between, before it is given up.
    public var attempts = 3
    /// Wait before an engine that failed is tried again; the next one waits twice as long.
    public var retryDelay = Duration.seconds(1)

    private let engine: Engine
    private let rescue: Engine?
    private let moved: @Sendable (CloudSpeechProblem) async -> Void

    /// - Parameters:
    ///   - rescue: takes over from a service on the internet that cannot be reached, and hears what it had not confirmed.
    ///   - moved: called when that happens.
    public init(_ engine: @escaping Engine, rescue: Engine? = nil, moved: @escaping @Sendable (CloudSpeechProblem) async -> Void = { _ in }) {
        self.engine = engine
        self.rescue = rescue
        self.moved = moved
    }

    /// Returns when the tape ended and everything on it was transcribed. Throws when no engine can.
    public func transcribe(_ tape: SpeechTape) async throws {
        var current = engine
        var isRescued = false
        var failures = 0
        while true {
            let confirmed = tape.confirmed
            do {
                return try await current(tape.play())
            } catch {
                try Task.checkCancellation()
                failures = tape.confirmed > confirmed ? 1 : failures + 1
                if let problem = error as? CloudSpeechProblem, let rescue, !isRescued {
                    // A connection that only broke is opened again at once; twice, and the meeting does not wait any more.
                    if problem.isLasting || failures >= attempts || tape.isEnded {
                        isRescued = true
                        failures = 0
                        current = rescue
                        await moved(problem)
                    } else if failures > 1 {
                        try await Task.sleep(for: retryDelay * (failures - 1))
                    }
                } else {
                    // Whoever ended the meeting does not wait for an engine that broke at the end.
                    if failures >= attempts || tape.isEnded { throw error }
                    try await Task.sleep(for: retryDelay * failures)
                }
            }
        }
    }
}
