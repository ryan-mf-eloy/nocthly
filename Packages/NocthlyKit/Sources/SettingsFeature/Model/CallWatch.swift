import NocthlyCore
import Observation

/// Knows whether a call is going on, to warn before a window of macOS shows up in it.
@Observable
final class CallWatch {
    /// Nocthly is assisting, or still writing the summary.
    private(set) var isAssisting = false
    private(set) var isDetected = false
    @ObservationIgnored private let control: any MeetingControlling

    init(control: any MeetingControlling) { self.control = control }

    var isInCall: Bool { isAssisting || isDetected }

    /// Runs until cancelled.
    func watch() async {
        async let live: Void = watchLive()
        async let detected: Void = watchDetected()
        _ = await (live, detected)
    }

    private func watchLive() async {
        for await meeting in control.live() {
            let isAssisting = meeting != nil
            if self.isAssisting != isAssisting { self.isAssisting = isAssisting }
        }
    }

    private func watchDetected() async {
        for await meeting in control.detected() { isDetected = meeting != nil }
    }
}
