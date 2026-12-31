import Foundation
import NocthlyCore
import PlayerFeature

/// What plays, for the closed notch: whether it shows, and the notice of a new track. Wakes up only when the player
/// changes something, and once after a pause.
final class PlayingWatch {
    struct Timing {
        /// A paused song stays this long.
        var afterPause = Duration.seconds(8)
        /// A new track arrives in pieces, and a person looking for a song passes by many.
        var settling = Duration.milliseconds(600)
        /// What changed this soon after the panel was open was asked for there.
        var afterPanel: TimeInterval = 2
        /// The first song to be heard of, when it is this far in, was playing before the app started.
        var begun: TimeInterval = 5
    }

    private let services: AppServices
    private let notch: NotchModel
    private let settings: SettingsStore
    private let memory: PlayerMemory
    private let timing: Timing
    private let onChange: @MainActor (Bool) -> Void

    private var playing: NowPlaying?
    private var isAlive = false
    private var leaving: Task<Void, Never>?
    /// The last track that was seen, announced or not.
    private var seen: String?
    private var hasAnswer = false
    private var announcing: Task<Void, Never>?
    private let notice = UUID()
    private var closedAt = Date.distantPast
    private var wasExpanded = false

    /// - Parameter onChange: whether something is to be seen beside the closed notch.
    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, memory: PlayerMemory = .shared, timing: Timing = Timing(),
        onChange: @escaping @MainActor (Bool) -> Void
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.memory = memory
        self.timing = timing
        self.onChange = onChange
    }

    func start() -> [Task<Void, Never>] {
        [
            Task { [weak self, stream = services.media.steadyNowPlaying()] in
                for await playing in stream { self?.take(playing) }
            },
            follow({ [settings] in settings.settings.player }) { [weak self] in self?.settingsChanged($0) },
            follow({ [notch] in notch.state.isExpanded }) { [weak self] in self?.panelChanged(isOpen: $0) },
            follow({ [notch, notice] in Self.isInTheWay(notice, in: notch.state) }) { [notch, notice] in
                if $0 { notch.send(.dismissPeek(id: notice)) }
            },
        ]
    }

    /// Ends the waits that are running. Whoever has the tasks cancels them.
    func stop() {
        leaving?.cancel()
        announcing?.cancel()
    }

    private func take(_ playing: NowPlaying?) {
        self.playing = playing
        if let playing { memory.remember(playing) }
        if playing == nil || playing?.isPlaying == true {
            leaving?.cancel()
            leaving = nil
            isAlive = playing != nil
        } else if isAlive, leaving == nil {
            // Something that was paused before the app started, such as a song of yesterday, never gets here.
            leaving = Task { [weak self, timing] in
                try? await Task.sleep(for: timing.afterPause)
                guard !Task.isCancelled, let self else { return }
                isAlive = false
                leaving = nil
                report()
            }
        }
        report()
        notice(playing)
    }

    private func settingsChanged(_ player: AppSettings.Player) {
        if !player.isEnabled { memory.forget() }
        if !player.isEnabled || !player.announcesTracks { announcing?.cancel() }
        report()
    }

    private func report() {
        let player = settings.settings.player
        onChange(isAlive && player.isEnabled && player.showsWhenClosed)
    }

    // MARK: The notice of a new track

    private func notice(_ playing: NowPlaying?) {
        // The first answer may be that nothing plays, while macOS is still being asked.
        let isFirst = seen == nil, isAtLaunch = !hasAnswer
        hasAnswer = true
        // The one that was paused at launch is known too, and plays on without a notice.
        guard let playing, playing.isPlaying || isFirst, playing.id != seen else { return }
        seen = playing.id
        announcing?.cancel()
        let wasOn = isFirst && (isAtLaunch || !playing.isPlaying || playing.position(at: Date()) > timing.begun)
        // At launch it is no news, a video is already in front of the person, and what was asked for here is on screen.
        guard !wasOn, playing.kind != .video, !notch.state.isExpanded, Date().timeIntervalSince(closedAt) > timing.afterPanel else { return }
        announcing = Task { [weak self, timing] in
            try? await Task.sleep(for: timing.settling)
            guard !Task.isCancelled, let self, mayAnnounce, await !services.meetingControl.isInCall() else { return }
            // The answer about the call took a moment.
            guard !Task.isCancelled, mayAnnounce, let current = self.playing, current.id == playing.id, current.isPlaying else { return }
            notch.send(.show(TrackNotice.peek(for: current, id: notice)))
        }
    }

    private var mayAnnounce: Bool {
        let state = notch.state, player = settings.settings.player
        guard player.isEnabled, player.announcesTracks, !state.isExpanded, !state.isPanicked, !state.isGreeting, state.permission == nil else { return false }
        return !state.peeks.contains { $0.id != notice } && !state.isInMeetingOrRecording
    }

    /// The panel shows more than the notice does, and what needs an answer does not wait behind a song.
    private static func isInTheWay(_ notice: UUID, in state: NotchState) -> Bool {
        state.peeks.contains { $0.id == notice } && (state.isExpanded || state.peeks.count > 1 || state.isInMeetingOrRecording)
    }

    private func panelChanged(isOpen: Bool) {
        if wasExpanded, !isOpen { closedAt = Date() }
        wasExpanded = isOpen
        if isOpen { announcing?.cancel() }
    }
}

extension NotchState {
    /// Nothing else moves on the screen then.
    var isInMeetingOrRecording: Bool {
        activities.contains { activity in
            switch activity {
            case .meeting, .recording: true
            case .agentWorking, .answering, .playing, .permission, .greeting: false
            }
        }
    }
}
