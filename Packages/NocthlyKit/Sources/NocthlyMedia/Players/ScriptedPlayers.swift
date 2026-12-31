import Foundation
import NocthlyCore

/// What is known about Music and Spotify without the adapter: what they announce and, with permission, what they answer.
struct ScriptedPlayers: Sendable {
    private struct Player: Sendable {
        var title = "", artist = "", album = ""
        var trackID: String?
        var duration: TimeInterval?
        var timeline: Timeline
        /// An announcement of Music has no position. Before the player was asked, or a song was seen starting, there is none.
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

    var playing: NowPlaying? { current.flatMap(playing) }

    /// The track of a player, while its cover is missing.
    func trackWithoutCover(of player: ScriptablePlayer) -> String? {
        players[player].flatMap { $0.artwork == nil ? $0.trackID : nil }
    }

    mutating func receive(_ event: PlayerEvent, at now: Date) {
        switch event {
        case .ended(let player): players[player] = nil
        case .announced(let news):
            guard news.state != .stopped else { players[news.player] = nil; return }
            let isNew = players[news.player].map { !news.title.isEmpty && ($0.title, $0.artist) != (news.title, news.artist) }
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
        guard let player = players[source], !player.title.isEmpty else { return nil }
        // Without a position there is no line to show, and nothing to seek from.
        let duration = player.knowsPosition ? player.duration : nil
        var commands: Set<MediaCommand.Kind> = []
        if !denied.contains(source) {
            commands = [.toggle, .play, .pause, .next, .previous, .shuffle, .repeats]
            if duration != nil { commands.formUnion([.seek, .skip]) }
        }
        return NowPlaying(
            title: player.title, artist: player.artist, album: player.album, app: source.id,
            name: name(source.id) ?? MediaApps.fallbackName(of: source.id),
            kind: player.trackID?.hasPrefix("spotify:episode:") == true ? .podcast : .music, artwork: player.artwork,
            duration: duration, timeline: player.timeline, isShuffled: player.isShuffled, repeatMode: player.repeatMode, commands: commands
        )
    }
}
