import Foundation
import NocthlyCore

/// The players themselves, by the ways macOS and their dictionaries document. They are heard when they announce a change
/// or begin to make a sound; AppleScript gives what plays, the position, the cover and the controls, once the person
/// allowed it. Nothing asks for that before a button is pressed.
actor ScriptedSource {
    struct Limits: Sendable {
        /// A new song comes in several announcements. The player is asked after the last one.
        var settling: Duration = .milliseconds(250)
        /// The player may still have the cover of the song before.
        var cover: Duration = .milliseconds(600)
        /// Whoever opens the player again sooner sees what was answered last.
        var rest: TimeInterval = 2
    }

    private let system: MediaSystem
    private let limits: Limits
    private var players: ScriptedPlayers
    private var questions: [ScriptablePlayer: (id: Int, task: Task<Void, Never>)] = [:]
    private var lastQuestion = 0
    /// The end of what plays in a player that does not tell when it goes on to something else.
    private var ends: [ScriptablePlayer: Task<Void, Never>] = [:]
    private var askedAt: [ScriptablePlayer: Date] = [:]
    /// While something better says what plays, the players are heard but not asked: each question starts a program.
    private var isAsking = true
    private var report: (@Sendable (PlayerReport) async -> Void)?
    private var reported: MediaSourceState = .someApps
    private let onAccess: @Sendable (MediaSourceState) async -> Void

    /// - Parameter onAccess: `denied` when macOS does not let this app control the player in use, `someApps` when it does.
    init(system: MediaSystem, limits: Limits = Limits(), onAccess: @escaping @Sendable (MediaSourceState) async -> Void) {
        self.system = system
        self.limits = limits
        self.onAccess = onAccess
        players = ScriptedPlayers(name: system.name)
    }

    /// Returns after the task was cancelled and nothing of it runs any more.
    func follow(_ report: @escaping @Sendable (PlayerReport) async -> Void) async {
        self.report = report
        reported = .someApps
        let events = system.events()
        await publish()
        askAll()
        for await event in events { await receive(event) }
        self.report = nil
        let open = questions.values.map(\.task) + Array(ends.values)
        questions = [:]
        ends = [:]
        askedAt = [:]
        for question in open { question.cancel() }
        for question in open { await question.value }
        players = ScriptedPlayers(name: system.name)
    }

    func setAsking(_ isAsking: Bool) {
        guard isAsking != self.isAsking else { return }
        self.isAsking = isAsking
        if isAsking { askAll() }
    }

    /// Somebody looks. A place chosen in the player itself is something no player tells.
    func refresh() {
        // One that is being asked already must get to answer, however often somebody looks.
        guard let player = players.current, questions[player] == nil, askedAt[player].map({ Date().timeIntervalSince($0) > limits.rest }) ?? true else { return }
        ask(player)
    }

    private func receive(_ event: PlayerEvent) async {
        players.receive(event, at: Date())
        switch event {
        case .switchedApp: return checkAccess()
        case .announced(let news):
            await publish()
            ask(news.player)
        case .sounded(let player, _):
            await publish()
            ask(player)
        case .ended(let player):
            questions.removeValue(forKey: player)?.task.cancel()
            ends.removeValue(forKey: player)?.cancel()
            await publish()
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
        await report(players.report)
    }

    /// Permission may have been given in System Settings.
    func checkAccess() {
        for player in players.denied { ask(player) }
    }

    // MARK: - Asking the player

    private func askAll() {
        for player in ScriptablePlayer.allCases where system.isRunning(player.id) { ask(player) }
    }

    private func ask(_ player: ScriptablePlayer) {
        guard report != nil, isAsking else { return }
        askedAt[player] = Date()
        questions[player]?.task.cancel()
        lastQuestion += 1
        let id = lastQuestion
        questions[player] = (id, Task {
            defer { if questions[player]?.id == id { questions[player] = nil } }
            try? await Task.sleep(for: limits.settling)
            guard !Task.isCancelled, isAsking else { return }
            await update(player)
        })
    }

    /// Without the permission it stays with what was heard.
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
        waitForEnd(of: player)
        await publish()
        guard let trackID = players.trackWithoutCover(of: player) else { return }
        let cover: Data?
        if let script = PlayerScript.cover(of: player) {
            try? await Task.sleep(for: limits.cover)
            guard !Task.isCancelled else { return }
            if case .text(let text) = await system.run(script), let answer = PlayerScript.cover(text), answer.trackID == trackID {
                cover = answer.picture
            } else {
                cover = nil
            }
        } else if let address = SpotifyCover.address(details.cover) {
            cover = await system.picture(address)
        } else {
            cover = nil
        }
        guard let cover, !Task.isCancelled else { return }
        players.receive(cover: cover, of: trackID, from: player)
        await publish()
    }

    /// One wait for each thing that plays, and none while nothing does.
    private func waitForEnd(of player: ScriptablePlayer) {
        ends.removeValue(forKey: player)?.cancel()
        guard let rest = players.rest(of: player, at: Date()) else { return }
        ends[player] = Task {
            // One that stays at its end is asked again now and then, not all the time.
            try? await Task.sleep(for: .seconds(rest > 1 ? rest + 1 : 10))
            guard !Task.isCancelled, players.rest(of: player, at: Date()) != nil else { return }
            ask(player)
        }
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
