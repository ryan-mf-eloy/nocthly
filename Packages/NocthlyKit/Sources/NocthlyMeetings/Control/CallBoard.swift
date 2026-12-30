import Foundation
import NocthlyCore

/// The call the user has not answered about yet, and who is watching for one.
final class CallBoard: Sendable {
    private struct State: Sendable {
        var call: DetectedMeeting?
        var listeners: [UUID: AsyncStream<DetectedMeeting?>.Continuation] = [:]
    }

    private let state = MutexBox(State())

    var hasListeners: Bool { state.withLock { !$0.listeners.isEmpty } }

    /// - Parameter onListenersChanged: called after a listener arrives or leaves.
    func stream(onListenersChanged: @escaping @Sendable () -> Void) -> AsyncStream<DetectedMeeting?> {
        let (stream, continuation) = AsyncStream.makeStream(of: DetectedMeeting?.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.listeners.removeValue(forKey: id) }
            onListenersChanged()
        }
        state.withLock {
            $0.listeners[id] = continuation
            continuation.yield($0.call)
        }
        onListenersChanged()
        return stream
    }

    func show(_ call: DetectedMeeting?) {
        state.withLock {
            guard $0.call != call else { return }
            $0.call = call
            for listener in $0.listeners.values { listener.yield(call) }
        }
    }
}
