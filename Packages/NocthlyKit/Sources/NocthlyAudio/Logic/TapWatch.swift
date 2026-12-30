import Foundation

/// Notices a tap that has only ever delivered zeros. macOS reports a missing permission in no other way.
struct SilenceWatch: Sendable {
    enum Change: Equatable { case none, onlySilence, soundAfterAll }

    static let limit: TimeInterval = 10

    private var silence: TimeInterval = 0
    private var hasWarned = false
    private var isDone = false

    /// Each change is returned once.
    mutating func observe(heardSound: Bool, isAppPlaying: Bool, elapsed: TimeInterval) -> Change {
        guard !isDone else { return .none }
        // Sound proves the permission, so later silence is only silence.
        if heardSound {
            isDone = true
            return hasWarned ? .soundAfterAll : .none
        }
        guard !hasWarned else { return .none }
        if isAppPlaying { silence += elapsed }
        guard silence >= Self.limit else { return .none }
        hasWarned = true
        return .onlySilence
    }
}

/// Decides when a tap whose device stopped calling back is built again.
struct StallWatch: Sendable {
    enum Action: Equatable { case none, rebuild, giveUp }

    static let limit: TimeInterval = 4
    static let attempts = 3

    private var stalled: TimeInterval = 0
    private var rebuilds = 0

    mutating func observe(delivered: Bool, isAppPlaying: Bool, elapsed: TimeInterval) -> Action {
        if delivered {
            stalled = 0
            rebuilds = 0
            return .none
        }
        // A tap may rest while its app plays nothing.
        guard isAppPlaying, rebuilds <= Self.attempts else { return .none }
        stalled += elapsed
        guard stalled >= Self.limit else { return .none }
        stalled = 0
        rebuilds += 1
        return rebuilds > Self.attempts ? .giveUp : .rebuild
    }
}
