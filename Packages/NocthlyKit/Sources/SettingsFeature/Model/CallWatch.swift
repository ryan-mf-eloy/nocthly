import NocthlyCore
import Observation

/// Knows whether a meeting is being assisted, which cannot be erased meanwhile.
@Observable
final class CallWatch {
    /// Nocthly is assisting, or still writing the summary.
    private(set) var isAssisting = false
    @ObservationIgnored private let control: any MeetingControlling

    init(control: any MeetingControlling) { self.control = control }

    /// Runs until cancelled.
    func watch() async {
        for await meeting in control.live() {
            let isAssisting = meeting != nil
            if self.isAssisting != isAssisting { self.isAssisting = isAssisting }
        }
    }
}
