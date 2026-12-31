import Foundation

/// When to look for a call again without being told to.
struct CallPace: Sendable {
    static let interval: TimeInterval = 3
    /// A browser announces its call around the moment its sound starts, and nothing tells when.
    static let settling: TimeInterval = 9

    private var lastChange: TimeInterval = 0

    mutating func somethingChanged(at time: TimeInterval) { lastChange = time }

    /// Seconds until the next look, or `nil` to sleep until something changes.
    ///
    /// - Parameters:
    ///   - isLikely: a call is running, or an app that may hold one has the microphone.
    ///   - deadline: seconds until a decision that waits for nothing but time.
    func pause(at time: TimeInterval, isLikely: Bool, deadline: TimeInterval?) -> TimeInterval? {
        guard isLikely || time - lastChange < Self.settling else { return deadline }
        return min(Self.interval, deadline ?? Self.interval)
    }
}
