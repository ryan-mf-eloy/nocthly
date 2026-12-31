import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// What the player shows, and what it asks of the app that plays.
@Observable
final class PlayerModel {
    /// The one on the screen: what plays or, once nothing does, the last thing that did. The cover, the colours and the
    /// words always belong to one another.
    private(set) var track: PlayingTrack?
    /// Nothing plays any more. `track` is only a memory.
    private(set) var isOver = false
    /// Before the first answer, a moment after it opens, nothing is drawn.
    private(set) var hasAnswer = false
    private(set) var source: MediaSourceState?
    /// Installed, to open one when nothing plays.
    private(set) var players: [MediaPlayerApp] = []
    private(set) var isResuming = false
    private(set) var push = Push()

    /// Asked for another track, with the way it leads. The cover gives way at once: the track itself takes a moment.
    struct Push: Hashable { var count = 0, step = 1 }

    @ObservationIgnored let way = TrackWay()
    @ObservationIgnored let notch: NotchModel
    @ObservationIgnored let fixedNow: Date?
    /// Where the timeline is held, as a fraction of it.
    @ObservationIgnored let fixedDrag: Double?
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let memory: PlayerMemory
    @ObservationIgnored private let covers: CoverStore
    @ObservationIgnored private let patience: Patience

    /// How long to wait for the apps.
    struct Patience {
        /// For the cover of a new track, which comes after its name.
        var cover = Duration.milliseconds(320)
        /// For the last app to go on by itself.
        var resuming = Duration.milliseconds(1600)
    }

    /// Enough to know a picture again.
    private struct Picture: Equatable {
        var id: String
        var artwork: Data?

        init(_ playing: NowPlaying) {
            id = playing.id
            artwork = playing.artwork
        }
    }

    @ObservationIgnored private var latest: NowPlaying?
    @ObservationIgnored private var shown: Picture?
    @ObservationIgnored private var coming: (picture: Picture, task: Task<Void, Never>)?
    @ObservationIgnored private var resuming: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var pressed: (step: Int, at: Date)?

    /// `fixedNow` and `fixedDrag` are for the scenes.
    init(
        services: AppServices, notch: NotchModel, settings: SettingsStore, memory: PlayerMemory = .shared, covers: CoverStore = .shared,
        patience: Patience = Patience(), fixedNow: Date? = nil, fixedDrag: Double? = nil
    ) {
        self.services = services
        self.notch = notch
        self.settings = settings
        self.memory = memory
        self.covers = covers
        self.patience = patience
        self.fixedNow = fixedNow
        self.fixedDrag = fixedDrag
    }

    var now: Date { fixedNow ?? Date() }
    /// Something is on, playing or paused.
    var playing: NowPlaying? { isOver ? nil : track?.playing }
    var isIdle: Bool { hasAnswer && playing == nil }
    var isOff: Bool { source == .off || !settings.settings.player.isEnabled }

    /// macOS keeps the app from controlling this very player.
    var isDenied: Bool {
        guard case .denied(let app) = source else { return false }
        return playing.map { $0.appName == app } ?? true
    }

    /// Nothing can be played from here until the person does something about it.
    var isBlocked: Bool { isDenied || source == .unavailable }

    // MARK: Following

    func followMedia() async {
        for await playing in services.media.steadyNowPlaying() { take(playing) }
    }

    func followSource() async {
        for await state in services.media.state() { source = state }
    }

    func findPlayers() async { players = await services.media.players() }

    func stop() {
        coming?.task.cancel()
        coming = nil
        resuming?.cancel()
        isResuming = false
    }

    func take(_ playing: NowPlaying?) {
        latest = playing
        guard let playing else { return end() }
        memory.remember(playing)
        resuming?.cancel()
        isResuming = false
        isOver = false
        let picture = Picture(playing)
        // What happens to it, such as a pause, does not wait for its cover.
        if track?.playing.id == playing.id { track?.playing = playing }
        if picture == shown { return forgetComing() }
        guard picture != coming?.picture else { return }
        prepare(playing, picture)
    }

    /// Nothing plays. What did stays on the screen, or what played before the player was opened.
    private func end() {
        forgetComing()
        isOver = true
        guard let last = memory.last, track?.playing.id != last.id else {
            hasAnswer = true
            return
        }
        prepare(last, Picture(last))
    }

    private func prepare(_ playing: NowPlaying, _ picture: Picture) {
        forgetComing()
        // Only the change from one track to the next is worth the wait for its picture.
        let isChange = track.map { $0.playing.id != playing.id } ?? false
        if let art = covers.ready(playing), playing.artwork != nil || !isChange { return show(playing, art) }
        coming = (picture, Task { [weak self, covers, patience] in
            if playing.artwork == nil { try? await Task.sleep(for: patience.cover) }
            guard !Task.isCancelled else { return }
            let art = await covers.art(for: playing)
            guard !Task.isCancelled, let self else { return }
            // Meanwhile it may have been paused, or have ended.
            let current = latest?.id == playing.id ? latest ?? playing : playing
            coming = nil
            show(current, art)
        })
    }

    private func show(_ playing: NowPlaying, _ art: CoverArt) {
        if let old = track?.playing, old.id != playing.id, old.appID == playing.appID {
            way.step = CGFloat(pressed.flatMap { now.timeIntervalSince($0.at) < 3 ? $0.step : nil } ?? 1)
        } else {
            way.step = 0
        }
        pressed = nil
        shown = Picture(playing)
        track = PlayingTrack(playing: playing, art: art)
        hasAnswer = true
    }

    private func forgetComing() {
        coming?.task.cancel()
        coming = nil
    }

    // MARK: Controls

    func accepts(_ kind: MediaCommand.Kind) -> Bool { playing?.commands.contains(kind) ?? false }

    var canToggle: Bool { playing?.toggling != nil }
    var canSkip: Bool { accepts(.skip) || (accepts(.seek) && playing?.duration != nil) }

    func toggle() {
        if let command = playing?.toggling { send(command) }
    }

    /// - Parameter step: 1 for the next one, -1 for the one before.
    func change(by step: Int) {
        guard accepts(step > 0 ? .next : .previous) else { return }
        pressed = (step, now)
        push = Push(count: push.count + 1, step: step)
        send(step > 0 ? .next : .previous)
    }

    /// - Parameter seconds: back when negative.
    func skip(_ seconds: TimeInterval) {
        guard let playing, canSkip else { return }
        let target = min(max(playing.position(at: now) + seconds, 0), playing.duration ?? .infinity)
        move(to: target)
        send(accepts(.skip) ? .skip(seconds) : .seek(target))
    }

    /// - Parameter track: the one the place was picked in. In the next one, which may have started meanwhile, it means nothing.
    func seek(to position: TimeInterval, in track: String) {
        // The next one plays before it is shown: it waits for its cover.
        guard latest?.id == track, playing?.id == track, let duration = playing?.duration, accepts(.seek) else { return }
        let target = min(max(position, 0), duration)
        move(to: target)
        send(.seek(target))
    }

    func toggleShuffle() {
        guard let isShuffled = playing?.isShuffled, accepts(.shuffle) else { return }
        send(.setShuffle(!isShuffled))
    }

    /// Off, then everything, then only this one, the order of every player.
    func turnRepeat() {
        guard let mode = playing?.repeatMode, accepts(.repeats) else { return }
        let next: NowPlaying.RepeatMode = switch mode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        send(.setRepeat(next))
    }

    /// Under the finger, not a moment later.
    private func move(to position: TimeInterval) {
        track?.playing.elapsed = position
        track?.playing.measuredAt = now
    }

    /// One after the other. Two that crossed on the way would leave the song where nobody asked for.
    private func send(_ command: MediaCommand) {
        sending = Task { [media = services.media, sending] in
            await sending?.value
            await media.send(command)
        }
    }

    // MARK: Ways out

    /// The app comes to the front, and the panel is out of its way.
    func open(_ app: String) {
        services.media.openApp(app)
        if !notch.isPinned { notch.send(.close) }
    }

    /// Plays the last thing again. An app that was closed, or forgot it, is opened instead.
    func resume() {
        guard isOver, let last = track?.playing, !isResuming else { return }
        isResuming = true
        send(.play)
        resuming = Task { [weak self, patience] in
            try? await Task.sleep(for: patience.resuming)
            guard !Task.isCancelled, let self else { return }
            isResuming = false
            open(last.appID)
        }
    }

    func turnOn() { settings.settings.player.isEnabled = true }

    func openPermission() {
        if let page = MediaSourceState.automationSettings { services.system.open(page) }
    }

    func openUpdates() { notch.send(.open(.settings(.privacy))) }
    func goBack() { notch.send(.open(.home)) }
}

/// The way of the last change of track. Read while the covers move, so the one that leaves knows it too.
final class TrackWay {
    /// 1 forward, -1 back, 0 when they have nothing to do with each other.
    var step: CGFloat = 0
}
