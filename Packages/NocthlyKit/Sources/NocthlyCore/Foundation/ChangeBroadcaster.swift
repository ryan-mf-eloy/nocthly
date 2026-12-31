import Foundation
import Synchronization

/// Fans a value out to any number of async listeners. A slow listener only sees the latest value.
public final class ChangeBroadcaster<Value: Sendable>: Sendable {
    private let listeners = Mutex<[UUID: AsyncStream<Value>.Continuation]>([:])

    public init() {}

    public func stream() -> AsyncStream<Value> {
        makeStream(first: { nil })
    }

    /// Like `stream()`, but delivers the current value first. `current` is read in the same step the listener is
    /// registered, so a change happening at the same moment is neither missed nor hidden by the older value.
    public func stream(startingWith current: @autoclosure () -> Value) -> AsyncStream<Value> {
        makeStream(first: { current() })
    }

    private func makeStream(first: () -> Value?) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { _ = $0.removeValue(forKey: id) }
        }
        listeners.withLock {
            $0[id] = continuation
            if let value = first() { continuation.yield(value) }
        }
        return stream
    }

    /// `value` is read in the same step it is delivered. When two threads announce a state they both changed, the
    /// last delivery then carries the last state. Never call this while holding the lock `value` needs.
    public func send(_ value: @autoclosure () -> Value) {
        listeners.withLock {
            let value = value()
            for continuation in $0.values { continuation.yield(value) }
        }
    }
}
