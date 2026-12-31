import Foundation
import NocthlyCore

/// Smooths loudness and limits how often it is reported.
struct LevelMeter: Sendable {
    static let maximumRate = 15.0

    private var level: Float = 0
    private var reported: Float = 0
    private var reportedAt: TimeInterval?

    /// The new level when it is time to report one and it changed.
    mutating func add(_ samples: some Collection<Float>, at time: TimeInterval) -> Float? {
        // Rises at once and falls slowly, like a VU meter.
        level = max(Loudness.level(rms: Loudness.rms(samples)), level * 0.75)
        if level < 0.01 { level = 0 }
        if let reportedAt, time - reportedAt < 1 / Self.maximumRate { return nil }
        guard abs(level - reported) >= 0.01 || (level == 0 && reported > 0) else { return nil }
        reported = level
        reportedAt = time
        return level
    }
}
