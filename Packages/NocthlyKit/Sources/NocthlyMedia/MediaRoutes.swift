import Foundation
import NocthlyCore

/// Chooses who says what plays: the adapter, which knows every app but goes through what Apple does not document, or the
/// players themselves, which are few and documented.
///
/// The adapter speaks while it makes sense. When a player says that it plays and the adapter is silent about it, or goes on
/// with something that is over, the player is believed, until the adapter says something new.
///
/// It has no clock and starts nothing, like `PlayingState`.
struct MediaRoutes: Sendable {
    enum Route: Sendable { case adapter, players }

    struct Limits: Sendable {
        /// How long one may be behind the other.
        var grace: TimeInterval = 1
    }

    private(set) var route: Route
    /// When the players take over, if nobody says anything until then.
    private(set) var deadline: Date?
    /// The adapter runs but never knew of what plays: this macOS closed its way.
    private(set) var isAdapterMute = false

    private let limits: Limits
    private var hasAdapter: Bool
    private var hasSpoken = false
    private var adapter: NowPlaying?
    private var adapterAt = Date.distantPast
    private var players = PlayerReport()
    /// When they last said something else than before.
    private var playersSince = Date.distantPast
    /// When they last named something else. A sound that begins or stops is no name: the one they gave before may be old.
    private var namedSince = Date.distantPast
    /// The app of what they said before nothing.
    private var overIn: String?

    init(hasAdapter: Bool, limits: Limits = Limits()) {
        self.hasAdapter = hasAdapter
        self.limits = limits
        route = hasAdapter ? .adapter : .players
    }

    var playing: NowPlaying? { route == .adapter ? adapter : players.playing }
    /// Whether what the players say is of use now, or may be in a moment.
    var needsPlayers: Bool { route == .players || adapter == nil }
    var readsEveryApp: Bool { hasAdapter && !isAdapterMute }

    mutating func hear(adapter news: NowPlaying?, at now: Date) {
        adapter = news
        adapterAt = now
        if news != nil {
            hasSpoken = true
            isAdapterMute = false
        }
        choose(at: now)
    }

    mutating func hear(players news: PlayerReport, at now: Date) {
        if let old = players.playing, news.playing == nil { overIn = old.appID }
        func words(_ report: PlayerReport) -> [String?] { [report.playing?.id, report.playing.map { "\($0.isPlaying)" }] }
        if words(news) != words(players) { playersSince = now }
        if news.playing?.id != players.playing?.id { namedSince = now }
        players = news
        choose(at: now)
    }

    /// The adapter does not work, or not any more.
    mutating func adapterEnded(at now: Date) {
        hasAdapter = false
        adapter = nil
        choose(at: now)
    }

    mutating func advance(to now: Date) { choose(at: now) }

    private mutating func choose(at now: Date) {
        deadline = nil
        guard hasAdapter else { route = .players; return }
        guard let since = quarrel else { route = .adapter; return }
        guard route != .players else { return }
        guard now >= since + limits.grace else { deadline = since + limits.grace; return }
        route = .players
        isAdapterMute = !hasSpoken
    }

    /// Since when the players know better. `nil` while they do not.
    private var quarrel: Date? {
        // A little before counts too: the two never speak at the same moment.
        let isBehind = adapterAt < playersSince - limits.grace
        guard let mine = players.playing else {
            return isBehind && adapter?.isPlaying == true && adapter?.appID == overIn ? playersSince : nil
        }
        // A sound that nobody can name may be anything, such as a preview.
        guard players.isNamed else { return nil }
        guard let adapter else { return mine.isPlaying || route == .players ? max(adapterAt, playersSince) : nil }
        guard isBehind else { return nil }
        let differs = adapter.appID == mine.appID
            ? (adapter.title != mine.title && adapterAt < namedSince - limits.grace) || adapter.isPlaying != mine.isPlaying
            // Two apps at once is macOS's to choose. One that stands still is not what plays.
            : mine.isPlaying && !adapter.isPlaying
        return differs || route == .players ? playersSince : nil
    }
}
