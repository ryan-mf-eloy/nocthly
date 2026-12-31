import Foundation

/// Where something is, and how fast it moves.
struct Timeline: Hashable, Sendable {
    var elapsed: TimeInterval = 0
    var measuredAt: Date
    var rate = 1.0
    var isPlaying = false

    func position(at date: Date) -> TimeInterval {
        elapsed + (isPlaying ? max(date.timeIntervalSince(measuredAt), 0) * rate : 0)
    }

    /// Stops or goes on from where it is now.
    mutating func set(isPlaying: Bool, rate: Double = 1, at date: Date) {
        elapsed = position(at: date)
        measuredAt = date
        self.isPlaying = isPlaying
        self.rate = rate
    }
}
