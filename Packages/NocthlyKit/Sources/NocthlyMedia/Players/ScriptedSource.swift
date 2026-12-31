import Foundation
import NocthlyCore

/// Music and Spotify, without the adapter. They announce each change by themselves; AppleScript gives the position, the
/// cover and the controls, once the person allowed it. Nothing asks for that before a button is pressed.
actor ScriptedSource: MediaSource {
    struct Limits: Sendable {
        /// A new song comes in several announcements. The player is asked after the last one.
        var settling: Duration = .milliseconds(250)
        /// Music may still have the cover of the song before.
        var cover: Duration = .milliseconds(600)
    }

    private let system: MediaSystem
    private let limits: Limits
    private var players: ScriptedPlayers
    private var questions: [ScriptablePlayer: Task<Void, Never>] = [:]
    private var report: (@Sendable (NowPlaying?) async -> Void)?
    private var reported: MediaSourceState = .someApps
    private let onAccess: @Sendable (MediaSourceState) async -> Void

    /// - Parameter onAccess: `denied` when macOS does not let this app control the player in use, `someApps` when it does.
    init(system: MediaSystem, limits: Limits = Limits(), onAccess: @escaping @Sendable (MediaSourceState) async -> Void) {
        self.system = system
        self.limits = limits
        self.onAccess = onAccess
        players = ScriptedPlayers(name: system.name)
    }

    func follow(_ report: @escaping @Sendable (NowPlaying?) async -> Void) async {
        self.report = report
        reported = .someApps
        let events = system.events()
        await publish()
        for player in ScriptablePlayer.allCases where system.isRunning(player.id) { ask(player) }
        for await event in events { await receive(event) }
        self.report = nil
        let open = questions.values
        questions = [:]
        for question in open { question.cancel() }
        for question in open { await question.value }
        players = ScriptedPlayers(name: system.name)
    }

    /// Something heard before this source was in use.
    func note(_ event: PlayerEvent) { players.receive(event, at: Date()) }

    private func receive(_ event: PlayerEvent) async {
        players.receive(event, at: Date())
        await publish()
        switch event {
        case .announced(let news): ask(news.player)
        case .ended(let player): questions.removeValue(forKey: player)?.cancel()
        }
    }

    private func publish() async {
        guard let report else { return }
        let state: MediaSourceState = if let player = players.current, players.denied.contains(player) {
            .denied(app: system.name(player.id) ?? MediaApps.fallbackName(of: player.id))
        } else {
            .someApps
        }
        if state != reported {
            reported = state
            await onAccess(state)
        }
        await report(players.playing)
    }

    /// Permission may have been given in System Settings.
    func checkAccess() {
        for player in players.denied { ask(player) }
    }

    // MARK: - Asking the player

    private func ask(_ player: ScriptablePlayer) {
        guard report != nil else { return }
        questions[player]?.cancel()
        questions[player] = Task {
            try? await Task.sleep(for: limits.settling)
            guard !Task.isCancelled else { return }
            await update(player)
        }
    }

    /// Without the permission it stays with what was announced.
    private func update(_ player: ScriptablePlayer) async {
        guard system.isRunning(player.id) else { return }
        let permission = await system.permission(player.id, false)
        guard !Task.isCancelled else { return }
        await learn(permission, about: player)
        guard permission == .granted else { return }
        guard case .text(let text) = await system.run(PlayerScript.details(player)), let reading = PlayerScript.reading(text),
              !Task.isCancelled
        else { return }
        guard case .details(let details) = reading else {
            players.receive(nil, from: player, at: Date())
            return await publish()
        }
        players.receive(details, from: player, at: Date())
        await publish()
        guard let trackID = players.trackWithoutCover(of: player) else { return }
        let cover: Data?
        switch player {
        case .music:
            try? await Task.sleep(for: limits.cover)
            guard !Task.isCancelled else { return }
            if case .text(let text) = await system.run(PlayerScript.musicCover), let answer = PlayerScript.cover(text), answer.trackID == trackID {
                cover = answer.picture
            } else {
                cover = nil
            }
        case .spotify:
            if let address = SpotifyCover.address(details.cover) { cover = await system.picture(address) } else { cover = nil }
        }
        guard let cover, !Task.isCancelled else { return }
        players.receive(cover: cover, of: trackID, from: player)
        await publish()
    }

    private func learn(_ permission: AutomationPermission, about player: ScriptablePlayer) async {
        switch permission {
        case .denied: guard players.denied.insert(player).inserted else { return }
        case .granted, .undecided: guard players.denied.remove(player) != nil else { return }
        case .unknown: return
        }
        await publish()
    }

    // MARK: - Commands

    func perform(_ command: MediaCommand, in app: String) async -> Bool {
        guard let player = ScriptablePlayer(rawValue: app), let script = PlayerScript.control(player, command), system.isRunning(app)
        else { return false }
        // The person pressed a button, so this is the moment for the question of macOS.
        let permission = await system.permission(app, true)
        await learn(permission, about: player)
        guard permission != .denied else { return false }
        let outcome = await system.run(script)
        if outcome == .denied { await learn(.denied, about: player) }
        guard case .text = outcome else { return false }
        // Not every change is announced: a seek is not.
        ask(player)
        return true
    }
}
