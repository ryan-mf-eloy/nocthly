import AssistantFeature
import CaptureFeature
import MeetingsFeature
import NocthlyCore

/// Keeps the closed notch in step with what runs in the background.
final class ActivityCenter {
    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let assistant: AssistantSession
    private let captures: CaptureFlow
    /// Another one in tests, where many run at once.
    var desk = MeetingsDesk.shared
    private var player: PlayingWatch?
    private var tasks: [Task<Void, Never>] = []
    private var current: [Source: LiveActivity] = [:]

    private enum Source: Hashable { case meeting, recording, assistant, answer, player }

    init(services: AppServices, notch: NotchModel, settings: SettingsStore, assistant: AssistantSession, captures: CaptureFlow) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.assistant = assistant
        self.captures = captures
    }

    func start() {
        guard tasks.isEmpty else { return }
        let player = PlayingWatch(services: services, notch: notch, settings: settings) { [weak self] in
            self?.set($0 ? .playing : nil, for: .player)
        }
        self.player = player
        tasks = [
            Task { [weak self, stream = services.meetingControl.live()] in
                for await live in stream { self?.set(Self.activity(of: live), for: .meeting) }
            },
            follow({ [captures] in captures.activity }) { [weak self] in self?.set($0, for: .recording) },
            follow({ [assistant] in assistant.activity }) { [weak self] in self?.set($0, for: .assistant) },
            follow({ [desk] in desk.activity }) { [weak self] in self?.set($0, for: .answer) },
        ] + player.start()
    }

    func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        player?.stop()
        player = nil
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
