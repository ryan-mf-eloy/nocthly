import Foundation
import Synchronization

/// Fans a value out to any number of async listeners. A slow listener only sees the latest value.
public final class ChangeBroadcaster<Value: Sendable>: Sendable {
    private let listeners = Mutex<[UUID: AsyncStream<Value>.Continuation]>([:])

    public init() {}

    public func stream() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { _ = $0.removeValue(forKey: id) }
        }
        listeners.withLock { $0[id] = continuation }
        return stream
    }

    public func send(_ value: Value) {
        for continuation in listeners.withLock({ Array($0.values) }) { continuation.yield(value) }
    }
}
