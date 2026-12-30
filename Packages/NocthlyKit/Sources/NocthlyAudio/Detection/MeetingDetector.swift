import CoreAudio
import Foundation
import NocthlyCore

/// Notices calls by which apps use the microphone and by the peer connections browsers announce.
///
/// Whether a process uses the microphone and which power assertions exist cannot be observed reliably, so both are read
/// every three seconds while somebody listens. A new or finished audio process is noticed at once.
public struct MeetingDetector: MeetingDetecting {
    private static let interval: TimeInterval = 3

    public init() {}

    public func meetings() -> AsyncStream<DetectedMeeting?> {
        AsyncStream { continuation in
            let task = Task(priority: .utility) {
                await Self.watch { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func watch(_ announce: (DetectedMeeting?) -> Void) async {
        let signals = CaptureSignals()
        let listener = PropertyListener(.system, kAudioHardwarePropertyProcessObjectList) { signals.send() }
        defer { withExtendedLifetime(listener) {} }

        var reader = CallSnapshotReader()
        var debouncer = CallDebouncer()
        let start = ContinuousClock.now
        var timer: Task<Void, Never>?
        defer { timer?.cancel() }
        signals.send()

        for await _ in signals.stream {
            let time = (ContinuousClock.now - start) / .seconds(1)
            let found = CallFinder.find(in: reader.read(), current: debouncer.current)
            for change in debouncer.update(found, at: time) {
                switch change {
                case .ended: announce(nil)
                case .started(var meeting):
                    meeting.title = CallSnapshotReader.title(of: meeting)
                    announce(meeting)
                }
            }
            let pause = min(Self.interval, debouncer.nextDeadline(after: time) ?? Self.interval)
            timer?.cancel()
            timer = Task {
                guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
                signals.send()
            }
        }
    }
}
