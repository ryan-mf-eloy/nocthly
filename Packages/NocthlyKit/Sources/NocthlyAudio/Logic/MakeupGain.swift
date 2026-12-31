import Foundation
import NocthlyCore

/// Lifts the built-in microphone array to a normal level.
///
/// While another app uses voice processing, macOS hands everybody else the array's raw channels, 30 to 50 dB below
/// the usual signal. Recognisers hear nothing at that level. The signal itself is fine, so gain is enough.
struct MakeupGain: Sendable {
    private(set) var decibels: Float = 0

    private static let window = 320
    private static let target: Float = -28
    private static let range: ClosedRange<Float> = 0...50
    private static let ceiling: Float = 0.7
    /// 2 dB per second: slow enough not to be heard as pumping.
    private static let step: Float = 0.04

    /// Levels of the last 1.5 s; the quietest is the room.
    private var recent: [Float] = []
    private var speechWindows = 0
    private var isCalibrated = false
    private var limit: Float = 1

    mutating func apply(to samples: inout [Float]) {
        var start = 0
        while start < samples.count {
            let end = min(start + Self.window, samples.count)
            adapt(to: Loudness.decibels(Loudness.rms(samples[start..<end])))
            let gain = pow(10, decibels / 20)
            for index in start..<end {
                let value = samples[index] * gain
                limit = min(1, limit + 0.0001)
                if abs(value) * limit > Self.ceiling { limit = Self.ceiling / abs(value) }
                samples[index] = value * limit
            }
            start = end
        }
    }

    private mutating func adapt(to level: Float) {
        guard level.isFinite else { return }
        let floor = recent.min() ?? level
        recent.append(level)
        if recent.count > 75 { recent.removeFirst() }
        speechWindows = level > floor + 8 ? speechWindows + 1 : 0
        // Three windows in a row, so that clicks do not move the gain.
        guard speechWindows >= 3 else { return }
        let error = Self.target - (level + decibels)
        guard isCalibrated else {
            // The first words go straight to their level instead of waiting for the slow steps.
            isCalibrated = true
            decibels = Self.range.clamp(error)
            return
        }
        guard abs(error) > 2 else { return }
        decibels = Self.range.clamp(decibels + (error > 0 ? Self.step : -Self.step))
    }
}

private extension ClosedRange {
    func clamp(_ value: Bound) -> Bound { Swift.min(Swift.max(value, lowerBound), upperBound) }
}
