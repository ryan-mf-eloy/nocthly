import Foundation
import Synchronization

/// Fans a value out to any number of async listeners. A slow listener only sees the latest value.
public final class ChangeBroadcaster<Value: Sendable>: Sendable {
    private let listeners = Mutex<[UUID: AsyncStream<Value>.Continuation]>([:])

    public init() {}

    public func stream() -> AsyncStream<Value> {
        makeStream(first: { nil })
    }

    /// Like `stream()`, but delivers the current value first. `current` is read after the listener is
    /// registered, so a change happening at the same moment is never missed.
    public func stream(startingWith current: @autoclosure () -> Value) -> AsyncStream<Value> {
        makeStream(first: { current() })
    }

    private func makeStream(first: () -> Value?) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { _ = $0.removeValue(forKey: id) }
        }
        listeners.withLock { $0[id] = continuation }
        if let value = first() { continuation.yield(value) }
        return stream
    }

    public func send(_ value: Value) {
        for continuation in listeners.withLock({ Array($0.values) }) { continuation.yield(value) }
    }
}
