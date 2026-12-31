import Foundation

/// 16 kHz mono audio at a point of what is being heard. Each chunk starts where the previous one ended.
public struct AudioChunk: Equatable, Sendable {
    /// What recognisers get.
    public static let sampleRate = 16_000.0

    public var samples: [Float]
    public var start: TimeInterval

    public init(samples: [Float], start: TimeInterval) {
        self.samples = samples
        self.start = start
    }

    public var end: TimeInterval { start + Double(samples.count) / Self.sampleRate }
}

public enum Loudness {
    public static func rms(_ samples: some Collection<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    public static func decibels(_ amplitude: Float) -> Float { amplitude > 0 ? 20 * log10(amplitude) : -.infinity }

    /// 0…1 for a waveform: quiet rooms rest at 0 and normal speech fills most of the range.
    public static func level(rms: Float) -> Float {
        let quiet: Float = -55, loud: Float = -12
        return min(max((decibels(rms) - quiet) / (loud - quiet), 0), 1)
    }
}
