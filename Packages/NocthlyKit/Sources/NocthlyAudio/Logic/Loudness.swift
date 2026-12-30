import Foundation

enum Loudness {
    static func rms(_ samples: some Collection<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    static func decibels(_ amplitude: Float) -> Float { amplitude > 0 ? 20 * log10(amplitude) : -.infinity }

    /// 0…1 for a waveform: quiet rooms rest at 0 and normal speech fills most of the range.
    static func level(rms: Float) -> Float {
        let quiet: Float = -55, loud: Float = -12
        return min(max((decibels(rms) - quiet) / (loud - quiet), 0), 1)
    }
}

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
