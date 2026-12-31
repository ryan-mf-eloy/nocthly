import Foundation
import NocthlyCore

/// What is shown: what the source says, and what the person just asked for until the app does it.
///
/// It has no clock and starts nothing. Whoever uses it says what time it is, and calls `advance` at `deadline`.
struct PlayingState: Sendable {
    struct Limits: Sendable {
        /// Between two songs an app often says that nothing plays.
        var gap: TimeInterval = 1
        /// How long an app may take to do what it was asked.
        var patience: TimeInterval = 2
        /// Positions closer than this are the same one.
        var slack: TimeInterval = 0.5
        /// Some apps say the new title first and the new artist later.
        var lateArtist: TimeInterval = 2
    }

    private struct Hope: Sendable {
        enum Change: Sendable {
            case playing(Bool), position(TimeInterval), shuffled(Bool), repeats(NowPlaying.RepeatMode)

            func isSameKind(as other: Self) -> Bool {
                switch (self, other) {
                case (.playing, .playing), (.position, .position), (.shuffled, .shuffled), (.repeats, .repeats): true
                default: false
                }
            }
        }

        var id: Int
        var change: Change
        var since: Date
    }

    private(set) var shown: NowPlaying?
    private let limits: Limits
    private var told: NowPlaying?
    /// When `told` became what plays.
    private var toldSince = Date.distantPast
    private var emptySince: Date?
    private var hopes: [Hope] = []
    private var lastHope = 0

    init(limits: Limits = Limits()) { self.limits = limits }

    /// When something changes without anybody saying anything.
    var deadline: Date? {
        (hopes.map { $0.since + limits.patience } + (emptySince.map { [$0 + limits.gap] } ?? [])).min()
    }

    // Each of these returns whether what is shown changed.

    mutating func receive(_ playing: NowPlaying?, at now: Date) -> Bool {
        guard var playing else {
            guard told != nil else { return false }
            emptySince = emptySince ?? now
            return advance(to: now)
        }
        emptySince = nil
        if let told, continues(told, playing, at: now) {
            playing.id = told.id
            playing.artwork = playing.artwork ?? told.artwork
        } else {
            let isSameApp = told?.appID == playing.appID
            hopes = hopes.filter { if case .position = $0.change { false } else { isSameApp } }
            toldSince = now
        }
        told = playing
        hopes = hopes.filter { !isDone($0, by: playing, at: now) }
        return update(at: now)
    }

    /// Nothing plays any more, and there is nothing to wait for.
    mutating func clear() -> Bool {
        let had = shown != nil
        self = PlayingState(limits: limits)
        return had
    }

    struct Expectation: Sendable {
        /// Takes it back, with `refuse`.
        var id: Int
        /// The command as something every app knows: play or pause instead of the other state, a place instead of a distance.
        var command: MediaCommand
        var changed: Bool
    }

    /// Shows what a command will do.
    mutating func expect(_ command: MediaCommand, at now: Date) -> Expectation {
        let command = plain(command, at: now)
        let change: Hope.Change
        switch command {
        case .play: change = .playing(true)
        case .pause, .toggle: change = .playing(false)
        case .seek(let position), .skip(let position): change = .position(position)
        // What comes next is not known, but the line goes back to the start at once.
        case .next, .previous: change = .position(0)
        case .setShuffle(let isOn): change = .shuffled(isOn)
        case .setRepeat(let mode): change = .repeats(mode)
        }
        lastHope += 1
        hopes = hopes.filter { !$0.change.isSameKind(as: change) } + [Hope(id: lastHope, change: change, since: now)]
        return Expectation(id: lastHope, command: command, changed: update(at: now))
    }

    private func plain(_ command: MediaCommand, at now: Date) -> MediaCommand {
        func place(_ position: TimeInterval) -> MediaCommand {
            .seek(position.isFinite ? min(max(position, 0), shown?.duration ?? 86_400) : 0)
        }
        return switch command {
        case .toggle: shown?.isPlaying == true ? .pause : .play
        case .skip(let seconds): place((shown?.position(at: now) ?? 0) + seconds)
        case .seek(let position): place(position)
        default: command
        }
    }

    mutating func refuse(_ id: Int, at now: Date) -> Bool {
        hopes = hopes.filter { $0.id != id }
        return update(at: now)
    }

    mutating func advance(to now: Date) -> Bool {
        if let emptySince, now >= emptySince + limits.gap { return clear() }
        hopes = hopes.filter { now < $0.since + limits.patience }
        return update(at: now)
    }

    // MARK: -

    /// Whether it is still the same thing playing.
    private func continues(_ old: NowPlaying, _ new: NowPlaying, at now: Date) -> Bool {
        guard old.appID == new.appID, old.title == new.title else { return false }
        return old.artist == new.artist || old.artist.isEmpty || new.artist.isEmpty || now < toldSince + limits.lateArtist
    }

    private func isDone(_ hope: Hope, by playing: NowPlaying, at now: Date) -> Bool {
        switch hope.change {
        case .playing(let isPlaying): playing.isPlaying == isPlaying
        // Measured after it was asked for: until then the old position may be close by chance.
        case .position: playing.measuredAt >= hope.since && isSamePosition(playing, applying([hope], to: playing), at: now)
        case .shuffled(let isOn): playing.isShuffled == isOn
        case .repeats(let mode): playing.repeatMode == mode
        }
    }

    private func applying(_ hopes: [Hope], to playing: NowPlaying) -> NowPlaying {
        var playing = playing
        for hope in hopes {
            switch hope.change {
            case .playing(let isPlaying):
                let since = max(hope.since, playing.measuredAt)
                playing.elapsed = playing.position(at: since)
                playing.measuredAt = since
                playing.isPlaying = isPlaying
            case .position(let position):
                playing.elapsed = position
                playing.measuredAt = hope.since
            case .shuffled(let isOn): playing.isShuffled = isOn
            case .repeats(let mode): playing.repeatMode = mode
            }
        }
        return playing
    }

    private func isSamePosition(_ a: NowPlaying, _ b: NowPlaying, at now: Date) -> Bool {
        abs(a.position(at: now) - b.position(at: now)) < limits.slack
    }

    private mutating func update(at now: Date) -> Bool {
        let next = told.map { applying(hopes, to: $0) }
        guard !saysTheSame(shown, next, at: now) else { return false }
        shown = next
        return true
    }

    /// Apps repeat themselves, with a position a few milliseconds away. That is not worth drawing again.
    private func saysTheSame(_ old: NowPlaying?, _ new: NowPlaying?, at now: Date) -> Bool {
        guard let old, var new else { return old == nil && new == nil }
        guard isSamePosition(old, new, at: now) else { return false }
        new.elapsed = old.elapsed
        new.measuredAt = old.measuredAt
        if let a = old.duration, let b = new.duration, abs(a - b) < limits.slack { new.duration = old.duration }
        return old == new
    }
}
