import Foundation
import NocthlyCore

/// What plays, as the players themselves say it.
struct PlayerReport: Hashable, Sendable {
    var playing: NowPlaying?
    /// Whether the player said what it is. Until it may be asked, a sound is all that is known of some, and then the name
    /// of the app stands for the title.
    var isNamed = false
}

/// What is known about the players without the adapter: what they announce, the sound they make and, with permission, what
/// they answer.
struct ScriptedPlayers: Sendable {
    private struct Player: Sendable {
        var title = "", artist = "", album = ""
        var trackID: String?
        var duration: TimeInterval?
        var timeline: Timeline
        /// An announcement of Music has no position, and a sound has none either. Before the player was asked, or a song was seen starting, there is none.
        var knowsPosition = false
        var isShuffled: Bool?
        var repeatMode: NowPlaying.RepeatMode?
        var artwork: Data?
        /// The last time it started, or was seen for the first time.
        var since: Date
    }

    private let name: @Sendable (String) -> String?
    private var players: [ScriptablePlayer: Player] = [:]
    /// Those macOS does not let this app control.
    var denied: Set<ScriptablePlayer> = []

    init(name: @escaping @Sendable (String) -> String?) { self.name = name }

    /// The one to show: the last one that started, among those that play before those that are paused.
    var current: ScriptablePlayer? {
        players.max { ($0.value.timeline.isPlaying ? 1 : 0, $0.value.since) < ($1.value.timeline.isPlaying ? 1 : 0, $1.value.since) }?.key
    }

    var report: PlayerReport {
        guard let current else { return PlayerReport() }
        return PlayerReport(playing: playing(current), isNamed: players[current]?.title.isEmpty == false)
    }

    /// When it ends by itself, for a player that does not tell. `nil` while that is not known.
    func rest(of player: ScriptablePlayer, at now: Date) -> TimeInterval? {
        guard player.announcement == nil, let state = players[player], state.timeline.isPlaying, state.knowsPosition, let duration = state.duration
        else { return nil }
        return max(duration - state.timeline.position(at: now), 0)
    }

    /// The track of a player, while its cover is missing.
    func trackWithoutCover(of player: ScriptablePlayer) -> String? {
        players[player].flatMap { $0.artwork == nil ? $0.trackID : nil }
    }

    mutating func receive(_ event: PlayerEvent, at now: Date) {
        switch event {
        case .switchedApp: break
        case .ended(let player): players[player] = nil
        case .sounded(let source, let isOn):
            // Those that announce what they do know better, once they did.
            guard source.announcement == nil || players[source]?.title.isEmpty != false, isOn || players[source] != nil else { return }
            var player = players[source] ?? Player(timeline: Timeline(measuredAt: now), since: now)
            set(&player, isPlaying: isOn, position: nil, at: now)
            players[source] = player
        case .announced(let news):
            guard news.state != .stopped else { players[news.player] = nil; return }
            // One that was only heard may be in the middle of its song, as if nothing was known of it.
            let known = players[news.player].flatMap { $0.title.isEmpty ? nil : $0 }
            let isNew = known.map { !news.title.isEmpty && ($0.title, $0.artist) != (news.title, news.artist) }
            var player = players[news.player] ?? Player(timeline: Timeline(measuredAt: now), since: now)
            if isNew != false {
                player = Player(timeline: Timeline(measuredAt: now), knowsPosition: isNew == true, isShuffled: player.isShuffled,
                                repeatMode: player.repeatMode, since: player.since)
                (player.title, player.artist, player.album) = (news.title, news.artist, news.album)
            }
            player.duration = news.duration ?? player.duration
            player.trackID = news.trackID ?? player.trackID
            set(&player, isPlaying: news.state == .playing, position: news.position, at: now)
            players[news.player] = player
        }
    }

    /// `nil` when the player says that it is stopped.
    mutating func receive(_ details: PlayerScript.Details?, from source: ScriptablePlayer, at now: Date) {
        guard let details else { players[source] = nil; return }
        var player = players[source] ?? Player(timeline: Timeline(measuredAt: now), since: now)
        let isSame = details.title.isEmpty || details.title == player.title
        if !isSame { player.artwork = nil }
        if !details.title.isEmpty { (player.title, player.artist, player.album) = (details.title, details.artist, details.album) }
        player.trackID = details.trackID.isEmpty ? (isSame ? player.trackID : nil) : details.trackID
        player.duration = details.duration ?? (isSame ? player.duration : nil)
        player.isShuffled = details.isShuffled
        player.repeatMode = details.repeatMode
        set(&player, isPlaying: details.isPlaying, position: details.position, at: now)
        players[source] = player
    }

    /// A cover that arrives after the song changed is of no use.
    mutating func receive(cover: Data, of trackID: String, from source: ScriptablePlayer) {
        if players[source]?.trackID == trackID { players[source]?.artwork = cover }
    }

    private func set(_ player: inout Player, isPlaying: Bool, position: TimeInterval?, at now: Date) {
        if isPlaying, !player.timeline.isPlaying { player.since = now }
        player.timeline.set(isPlaying: isPlaying, at: now)
        guard let position else { return }
        player.timeline.elapsed = position
        player.knowsPosition = true
    }

    private func playing(_ source: ScriptablePlayer) -> NowPlaying? {
        guard let player = players[source] else { return nil }
        let name = name(source.id) ?? MediaApps.fallbackName(of: source.id)
        // Without a position there is no line to show, and nothing to seek from.
        let duration = player.knowsPosition ? player.duration : nil
        var commands: Set<MediaCommand.Kind> = []
        if !denied.contains(source) {
            commands = source.commands
            if duration == nil { commands.subtract([.seek, .skip]) }
        }
        return NowPlaying(
            title: player.title.isEmpty ? name : player.title, artist: player.artist, album: player.album, app: source.id,
            name: name, kind: source.kind(of: player.trackID), artwork: player.artwork,
            duration: duration, timeline: player.timeline, isShuffled: player.isShuffled, repeatMode: player.repeatMode, commands: commands
        )
    }
}
