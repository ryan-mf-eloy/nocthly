import Foundation
import NocthlyCore

/// Keeps a captured stream aligned with the meeting. Missing audio becomes silence, so the position in the
/// stream always tells the time in the meeting, whatever the device did meanwhile.
struct StreamTimeline: Sendable {
    /// What recognisers and files get: 16 kHz mono.
    static let sampleRate = AudioChunk.sampleRate

    struct Placement: Equatable {
        /// Samples of silence to add before the audio.
        var silence = 0
        /// Samples to drop from the start of the audio because their time is already filled.
        var skipped = 0
    }

    /// Meeting time of the first sample; `nil` before any audio.
    private(set) var origin: TimeInterval?
    private(set) var count = 0

    /// Host time and sample count drift apart by a few milliseconds per minute; smaller differences are not gaps.
    private let gapTolerance = 0.25
    private let overlapTolerance = 0.5

    /// Meeting time of the next sample.
    var end: TimeInterval? { origin.map { $0 + Double(count) / Self.sampleRate } }

    mutating func place(_ samples: Int, at time: TimeInterval) -> Placement {
        guard let end else {
            origin = max(0, time)
            count = samples
            return Placement()
        }
        var placement = Placement()
        let gap = time - end
        if gap > gapTolerance {
            placement.silence = Int(gap * Self.sampleRate)
        } else if gap < -overlapTolerance {
            placement.skipped = min(samples, Int(-gap * Self.sampleRate))
        }
        count += placement.silence + samples - placement.skipped
        return placement
    }

    /// Silence that brings a stream without audio up to `time`. Recognisers only finish a phrase when audio follows it.
    mutating func fill(until time: TimeInterval) -> Int {
        guard let end, time - end > gapTolerance else { return 0 }
        let silence = Int((time - end) * Self.sampleRate)
        count += silence
        return silence
    }
}
