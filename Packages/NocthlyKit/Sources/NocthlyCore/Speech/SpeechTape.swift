import Foundation

/// Keeps what one source said until somebody confirms having understood it, so that whoever takes over after a
/// failure hears it again. Each listener gets a stream of its own: cancelling one ends only that one.
public final class SpeechTape: Sendable {
    private struct State {
        var kept: [AudioChunk] = []
        var length: TimeInterval = 0
        var confirmed: TimeInterval = -.infinity
        var listener: AsyncStream<AudioChunk>.Continuation?
        var isEnded = false
    }

    /// The oldest audio goes first past this.
    public static let limit: TimeInterval = 60

    private let state = MutexBox(State())

    public init() {}

    public func add(_ chunk: AudioChunk) {
        state.withLock { state in
            state.kept.append(chunk)
            state.length += chunk.end - chunk.start
            var surplus = 0
            while state.length > Self.limit, surplus < state.kept.count - 1 {
                state.length -= state.kept[surplus].end - state.kept[surplus].start
                surplus += 1
            }
            state.kept.removeFirst(surplus)
            state.listener?.yield(chunk)
        }
    }

    /// No more audio comes.
    public func end() {
        state.withLock {
            $0.isEnded = true
            $0.listener?.finish()
            $0.listener = nil
        }
    }

    public var isEnded: Bool { state.withLock { $0.isEnded } }

    /// Up to where the audio was understood.
    public var confirmed: TimeInterval { state.withLock { $0.confirmed } }

    /// What is before `time` was understood and is not needed again.
    public func confirm(until time: TimeInterval) {
        state.withLock { state in
            guard time > state.confirmed else { return }
            state.confirmed = time
            let count = state.kept.prefix { $0.end <= time }.count
            state.length -= state.kept.prefix(count).reduce(0) { $0 + $1.end - $1.start }
            state.kept.removeFirst(count)
        }
    }

    /// Everything not confirmed yet and then what comes. The previous stream ends.
    public func play() -> AsyncStream<AudioChunk> {
        let (stream, continuation) = AsyncStream.makeStream(of: AudioChunk.self, bufferingPolicy: .unbounded)
        state.withLock { state in
            state.listener?.finish()
            for chunk in state.kept { continuation.yield(chunk) }
            if state.isEnded {
                continuation.finish()
            } else {
                state.listener = continuation
            }
        }
        return stream
    }
}
