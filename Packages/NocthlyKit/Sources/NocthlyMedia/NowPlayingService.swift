import Foundation
import NocthlyCore

/// What plays on the Mac. Two ways are heard: the adapter, which knows every app, and the players that document how to be
/// asked. `MediaRoutes` says which one is right. The person may want only the second one, and while
/// `AppSettings.Player.isEnabled` is off nothing of either runs.
public actor NowPlayingService: MediaService {
    struct Limits: Sendable {
        var playing = PlayingState.Limits()
        var routes = MediaRoutes.Limits()
        var scripted = ScriptedSource.Limits()
    }

    private enum Mode: Hashable { case off, everyWay, officialWays }

    private let adapter: (any MediaSource)?
    private let system: MediaSystem
    private let limits: Limits
    private let settings: @Sendable () -> AppSettings
    private let usesOnlyOfficialWays: @Sendable (AppSettings) -> Bool
    private let updates: @Sendable () -> AsyncStream<AppSettings>

    private nonisolated let shown = MutexBox<NowPlaying?>(nil)
    private nonisolated let origin = MutexBox(MediaSourceState.off)
    private nonisolated let playingChanges = ChangeBroadcaster<NowPlaying?>()
    private nonisolated let originChanges = ChangeBroadcaster<MediaSourceState>()

    private var playing: PlayingState
    private var routes: MediaRoutes
    private var mode = Mode.off
    private var following: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private lazy var scripted = ScriptedSource(system: system, limits: limits.scripted) { [weak self] in await self?.learn($0) }
    /// What the players say about the permission to control them.
    private var access = MediaSourceState.someApps
    private var isAskingPlayers = true
    /// The app that played last, to play it again.
    private var lastApp: String?
    private var alarm: (at: Date, task: Task<Void, Never>)?

    private var lastCommand: Task<Bool, Never>?
    private var lastSeek = 0

    #if os(macOS)
    /// - Parameters:
    ///   - adapter: See `AdapterFiles.inside`. Without it only the players in `ScriptablePlayer` are followed.
    ///   - usesOnlyOfficialWays: Whether the person wants nothing but what Apple and the players document.
    ///   - updates: Every change of the settings from the moment it is called.
    public init(
        adapter: AdapterFiles?, settings: @escaping @Sendable () -> AppSettings,
        usesOnlyOfficialWays: @escaping @Sendable (AppSettings) -> Bool = { _ in false },
        updates: @escaping @Sendable () -> AsyncStream<AppSettings>
    ) {
        let system = MediaSystem.live
        self.init(
            adapter: adapter.map { AdapterSource($0, reader: AdapterReader(ownID: system.ownID, name: system.name)) },
            system: system, settings: settings, usesOnlyOfficialWays: usesOnlyOfficialWays, updates: updates
        )
    }
    #endif

    init(
        adapter: (any MediaSource)?, system: MediaSystem, limits: Limits = Limits(),
        settings: @escaping @Sendable () -> AppSettings, usesOnlyOfficialWays: @escaping @Sendable (AppSettings) -> Bool = { _ in false },
        updates: @escaping @Sendable () -> AsyncStream<AppSettings>
    ) {
        self.adapter = adapter
        self.system = system
        self.limits = limits
        self.settings = settings
        self.usesOnlyOfficialWays = usesOnlyOfficialWays
        self.updates = updates
        playing = PlayingState(limits: limits.playing)
        routes = MediaRoutes(hasAdapter: false)
    }

    // MARK: - Following the settings

    public func start() {
        guard following == nil else { return }
        let updates = updates()
        following = Task {
            await use(mode(for: settings()))
            for await settings in updates { await use(mode(for: settings)) }
        }
    }

    /// Returns when nothing reads what plays any more.
    public func stop() async {
        following?.cancel()
        await following?.value
        following = nil
        await use(.off)
    }

    private func mode(for settings: AppSettings) -> Mode {
        !settings.player.isEnabled ? .off : usesOnlyOfficialWays(settings) ? .officialWays : .everyWay
    }

    private func use(_ mode: Mode) async {
        guard mode != self.mode else { return }
        self.mode = mode
        lastCommand?.cancel()
        work?.cancel()
        await work?.value
        work = nil
        let adapter = mode == .everyWay ? adapter : nil
        routes = MediaRoutes(hasAdapter: adapter != nil, limits: limits.routes)
        settle(playing.clear())
        guard mode != .off else { return setOrigin(.off) }
        access = .someApps
        isAskingPlayers = true
        await scripted.setAsking(true)
        updateOrigin()
        work = Task { await run(adapter) }
    }

    /// Both ways at the same time: the players only say what they say by themselves while the adapter does its work.
    private func run(_ adapter: (any MediaSource)?) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.scripted.follow { [weak self] in await self?.hear($0) } }
            guard let adapter else { return }
            group.addTask {
                await adapter.follow { [weak self] in await self?.hear($0) }
                await self.adapterEnded()
            }
        }
    }

    // A report may have been on its way when its source was let go.

    private func hear(_ news: NowPlaying?) async {
        guard !Task.isCancelled else { return }
        let now = Date()
        routes.hear(adapter: news, at: now)
        await follow(isNews: routes.route == .adapter, at: now)
    }

    private func hear(_ news: PlayerReport) async {
        guard !Task.isCancelled else { return }
        let now = Date(), before = routes.route
        routes.hear(players: news, at: now)
        await follow(isNews: routes.route == .players || routes.route != before, at: now)
    }

    private func adapterEnded() async {
        guard !Task.isCancelled else { return }
        let now = Date()
        routes.adapterEnded(at: now)
        await follow(isNews: true, at: now)
    }

    /// - Parameter isNews: whether the one that is believed said something, or another one is believed now.
    private func follow(isNews: Bool, at now: Date) async {
        // First where it comes from: whoever sees the song may look at that next.
        updateOrigin()
        settle(isNews ? playing.receive(routes.playing, at: now) : false)
        guard routes.needsPlayers != isAskingPlayers else { return }
        isAskingPlayers.toggle()
        await scripted.setAsking(isAskingPlayers)
    }

    private func learn(_ access: MediaSourceState) {
        self.access = access
        updateOrigin()
    }

    private func updateOrigin() {
        guard mode != .off else { return }
        if routes.route == .players, case .denied = access { return setOrigin(access) }
        setOrigin(routes.readsEveryApp ? .everyApp : .someApps)
    }

    // MARK: - Telling

    public nonisolated func nowPlaying() -> AsyncStream<NowPlaying?> {
        Task { await refresh() }
        return playingChanges.stream(startingWith: shown.withLock { $0 })
    }

    private func refresh() async {
        if mode != .off, routes.route == .players { await scripted.refresh() }
    }

    public nonisolated func state() -> AsyncStream<MediaSourceState> {
        // Whoever looks may have just come back from System Settings.
        if case .denied = origin.withLock({ $0 }) { Task { await scripted.checkAccess() } }
        return originChanges.stream(startingWith: origin.withLock { $0 })
    }

    private func setOrigin(_ new: MediaSourceState) {
        let isNew = origin.withLock { origin in
            defer { origin = new }
            return origin != new
        }
        if isNew { originChanges.send(new) }
    }

    /// Tells what changed, and comes back when the next change comes by itself.
    private func settle(_ changed: Bool) {
        if changed {
            lastApp = playing.shown?.appID ?? lastApp
            shown.withLock { $0 = playing.shown }
            playingChanges.send(shown.withLock { $0 })
        }
        guard let deadline = [playing.deadline, routes.deadline].compactMap(\.self).min() else {
            alarm?.task.cancel()
            alarm = nil
            return
        }
        guard deadline != alarm?.at else { return }
        alarm?.task.cancel()
        alarm = (deadline, Task {
            try? await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            alarm = nil
            await wake(at: Date())
        })
    }

    private func wake(at now: Date) async {
        let before = routes.route
        routes.advance(to: now)
        if routes.route != before { await follow(isNews: true, at: now) }
        settle(playing.advance(to: now))
    }

    // MARK: - Commands

    public func send(_ command: MediaCommand) async {
        guard mode != .off else { return }
        guard let current = playing.shown else { return await playAgain(command) }
        guard current.commands.contains(command.kind) else { return }
        let expected = playing.expect(command, at: Date())
        settle(expected.changed)
        if await !perform(expected.command, in: current.appID) { settle(playing.refuse(expected.id, at: Date())) }
    }

    /// One at a time, in the order they were asked for. Of several places in a row only the last one matters.
    private func perform(_ command: MediaCommand, in app: String) async -> Bool {
        var isSeek = false
        if case .seek = command { isSeek = true }
        if isSeek { lastSeek += 1 }
        let turn = lastSeek
        let task = Task { [previous = lastCommand] in
            _ = await previous?.value
            guard !isSeek || turn == lastSeek else { return true }
            return await order(command, from: app)
        }
        lastCommand = task
        return await task.value
    }

    /// The adapter reaches only the app that macOS chose. A player can always be told by its own name.
    private func order(_ command: MediaCommand, from app: String) async -> Bool {
        guard !Task.isCancelled else { return false }
        if routes.route == .adapter, let adapter {
            switch await adapter.perform(command, in: app) {
            case .done: return true
            case .unsure: return false
            case .refused: break
            }
        }
        guard !Task.isCancelled else { return false }
        return await scripted.perform(command, in: app)
    }

    /// Nothing plays: whatever played last goes on, or at least opens.
    private func playAgain(_ command: MediaCommand) async {
        guard command == .play || command == .toggle, let app = lastApp else { return }
        if system.isRunning(app), await perform(.play, in: app) { return }
        await system.open(app)
    }

    public func players() -> [MediaPlayerApp] {
        MediaApps.players.compactMap { player in system.name(player.id).map { MediaPlayerApp(id: player.id, name: $0) } }
    }

    @MainActor public func openApp(_ id: String) { system.open(id) }
}
