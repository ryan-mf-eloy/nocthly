import AssistantFeature
import CaptureFeature
import NocthlyCore
import Observation

/// Keeps the closed notch in step with what runs in the background.
final class ActivityCenter {
    private let services: AppServices
    private let notch: NotchModel
    private let assistant: AssistantSession
    private let captures: CaptureFlow
    private var tasks: [Task<Void, Never>] = []
    private var current: [Source: LiveActivity] = [:]

    private enum Source: Hashable { case meeting, recording, assistant }

    init(services: AppServices, notch: NotchModel, assistant: AssistantSession, captures: CaptureFlow) {
        self.services = services
        self.notch = notch
        self.assistant = assistant
        self.captures = captures
    }

    func start() {
        guard tasks.isEmpty else { return }
        tasks = [
            Task { [weak self, stream = services.meetingControl.live()] in
                for await live in stream { self?.set(Self.activity(of: live), for: .meeting) }
            },
            Task { [weak self, captures] in
                for await activity in Observations({ captures.activity }) { self?.set(activity, for: .recording) }
            },
            Task { [weak self, assistant] in
                for await activity in Observations({ assistant.activity }) { self?.set(activity, for: .assistant) }
            },
        ]
    }

    func stop() {
        for task in tasks { task.cancel() }
        tasks = []
    }

    /// A meeting changes many times per second; the notch only cares when it starts and ends.
    private func set(_ activity: LiveActivity?, for source: Source) {
        guard current[source] != activity else { return }
        current[source] = activity
        notch.send(.activities(current.values.sorted { $0.priority > $1.priority }))
    }

    static func activity(of live: LiveMeeting?) -> LiveActivity? {
        guard let live else { return nil }
        switch live.status {
        case .preparing, .listening, .failed: return .meeting(id: live.record.meeting.id, startedAt: live.record.meeting.startedAt)
        case .finishing: return nil
        }
    }
}
