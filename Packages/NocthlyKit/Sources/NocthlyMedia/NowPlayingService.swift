import Foundation
import NocthlyCore

/// What plays on the Mac. It reads every app through the adapter, and only Music and Spotify when a new macOS closes
/// that way. While `AppSettings.Player.isEnabled` is off nothing of it runs.
public actor NowPlayingService: MediaService {
    struct Limits: Sendable {
        var playing = PlayingState.Limits()
        /// How long the adapter may say nothing after a player announced that it plays.
        var silence: Duration = .seconds(3)
        var scripted = ScriptedSource.Limits()
    }

    private let adapter: (any MediaSource)?
    private let system: MediaSystem
    private let limits: Limits
    private let settings: @Sendable () -> AppSettings
    private let updates: @Sendable () -> AsyncStream<AppSettings>

    private nonisolated let shown = MutexBox<NowPlaying?>(nil)
    private nonisolated let origin = MutexBox(MediaSourceState.off)
    private nonisolated let playingChanges = ChangeBroadcaster<NowPlaying?>()
    private nonisolated let originChanges = ChangeBroadcaster<MediaSourceState>()

    private var playing: PlayingState
    private var following: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var source: (any MediaSource)?
    private lazy var scripted = ScriptedSource(system: system, limits: limits.scripted) { [weak self] in await self?.setOrigin($0) }
    /// Whether the adapter ever told something that plays. From then on its silence means silence.
    private var adapterSpoke = false
    /// The app that played last, to play it again.
    private var lastApp: String?
    private var alarm: (at: Date, task: Task<Void, Never>)?

    private var lastCommand: Task<Bool, Never>?
    private var lastSeek = 0

    #if os(macOS)
    /// - Parameters:
    ///   - adapter: See `AdapterFiles.inside`. Without it only Music and Spotify are followed.
    ///   - updates: Every change of the settings from the moment it is called.
    public init(
        adapter: AdapterFiles?, settings: @escaping @Sendable () -> AppSettings,
        updates: @escaping @Sendable () -> AsyncStream<AppSettings>
    ) {
        let system = MediaSystem.live
        self.init(
            adapter: adapter.map { AdapterSource($0, reader: AdapterReader(ownID: system.ownID, name: system.name)) },
            system: system, settings: settings, updates: updates
        )
    }
    #endif

    init(
        adapter: (any MediaSource)?, system: MediaSystem, limits: Limits = Limits(),
        settings: @escaping @Sendable () -> AppSettings, updates: @escaping @Sendable () -> AsyncStream<AppSettings>
    ) {
        self.adapter = adapter
        self.system = system
        self.limits = limits
        self.settings = settings
        self.updates = updates
        playing = PlayingState(limits: limits.playing)
    }

    // MARK: - Following the settings

    public func start() {
        guard following == nil else { return }
        let updates = updates()
        following = Task {
            await setEnabled(settings().player.isEnabled)
            for await settings in updates { await setEnabled(settings.player.isEnabled) }
        }
    }

    /// Returns when nothing reads what plays any more.
    public func stop() async {
        following?.cancel()
        await following?.value
        following = nil
        await setEnabled(false)
    }

    private func setEnabled(_ isEnabled: Bool) async {
        guard isEnabled != (work != nil) else { return }
        if isEnabled {
            work = Task { await run() }
        } else {
            source = nil
            lastCommand?.cancel()
            work?.cancel()
            await work?.value
            work = nil
            adapterSpoke = false
            settle(playing.clear())
            setOrigin(.off)
        }
    }

    private func run() async {
        if let adapter {
            source = adapter
            setOrigin(.everyApp)
            await follow(adapter)
            guard !Task.isCancelled else { return }
            settle(playing.receive(nil, at: Date()))
        }
        source = scripted
        setOrigin(.someApps)
        await scripted.follow { [weak self] in await self?.receive($0) }
    }

    /// Returns when the adapter ends, or when it says nothing about something that certainly plays.
    private func follow(_ adapter: any MediaSource) async {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { [weak self] in
                await adapter.follow { [weak self] in await self?.receive($0) }
                return true
            }
            group.addTask { await self.isSilent() }
            for await isOver in group where isOver { group.cancelAll() }
        }
    }

    /// macOS may let the adapter run and tell it nothing. The players themselves announce that they play.
    private func isSilent() async -> Bool {
        for await event in system.events() {
            if adapterSpoke { return false }
            await scripted.note(event)
            guard case .announced(let news) = event, news.state == .playing, !news.title.isEmpty, system.isRunning(news.player.id)
            else { continue }
            try? await Task.sleep(for: limits.silence)
            if Task.isCancelled || adapterSpoke { return false }
            if system.isRunning(news.player.id) { return true }
        }
        return false
    }

    private func receive(_ news: NowPlaying?) {
        // A report that was on its way when the source was let go.
        guard !Task.isCancelled else { return }
        if news != nil { adapterSpoke = true }
        settle(playing.receive(news, at: Date()))
    }

    // MARK: - Telling

    public nonisolated func nowPlaying() -> AsyncStream<NowPlaying?> { playingChanges.stream(startingWith: shown.withLock { $0 }) }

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
        guard let deadline = playing.deadline else {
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
            settle(playing.advance(to: Date()))
        })
    }

    // MARK: - Commands

    public func send(_ command: MediaCommand) async {
        guard let source else { return }
        guard let current = playing.shown else { return await playAgain(command, with: source) }
        guard current.commands.contains(command.kind) else { return }
        let expected = playing.expect(command, at: Date())
        settle(expected.changed)
        if await !perform(expected.command, in: current.appID, with: source) { settle(playing.refuse(expected.id, at: Date())) }
    }

    /// One at a time, in the order they were asked for. Of several places in a row only the last one matters.
    private func perform(_ command: MediaCommand, in app: String, with source: any MediaSource) async -> Bool {
        var isSeek = false
        if case .seek = command { isSeek = true }
        if isSeek { lastSeek += 1 }
        let turn = lastSeek
        let task = Task { [previous = lastCommand] in
            _ = await previous?.value
            guard !isSeek || turn == lastSeek else { return true }
            return await source.perform(command, in: app)
        }
        lastCommand = task
        return await task.value
    }

    /// Nothing plays: whatever played last goes on, or at least opens.
    private func playAgain(_ command: MediaCommand, with source: any MediaSource) async {
        guard command == .play || command == .toggle, let app = lastApp else { return }
        if system.isRunning(app), await perform(.play, in: app, with: source) { return }
        await system.open(app)
    }

    public func players() -> [MediaPlayerApp] {
        MediaApps.players.compactMap { player in system.name(player.id).map { MediaPlayerApp(id: player.id, name: $0) } }
    }

    @MainActor public func openApp(_ id: String) { system.open(id) }
}
