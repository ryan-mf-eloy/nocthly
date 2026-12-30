import Foundation

/// Notices a tap that has only ever delivered zeros. macOS reports a missing permission in no other way.
struct SilenceWatch: Sendable {
    static let limit: TimeInterval = 10

    private var silence: TimeInterval = 0
    private var isDone = false

    /// - Returns: `true` once, when the warning is due.
    mutating func observe(heardSound: Bool, isAppPlaying: Bool, elapsed: TimeInterval) -> Bool {
        guard !isDone else { return false }
        // Sound proves the permission, so later silence is only silence.
        if heardSound { isDone = true; return false }
        if isAppPlaying { silence += elapsed }
        guard silence >= Self.limit else { return false }
        isDone = true
        return true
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
