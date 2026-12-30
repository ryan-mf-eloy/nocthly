import Foundation

/// Turns the audio hardware's host time into seconds since the meeting started.
struct MeetingClock: Sendable {
    let origin: UInt64
    let secondsPerTick: Double

    /// Negative for audio captured before the meeting started.
    func seconds(atHostTime hostTime: UInt64) -> TimeInterval {
        Double(Int64(bitPattern: hostTime &- origin)) * secondsPerTick
    }
}
