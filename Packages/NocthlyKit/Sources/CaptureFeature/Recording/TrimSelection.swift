import CoreGraphics
import Foundation
import NocthlyCapture

/// The part of a recording to keep, in seconds.
nonisolated struct TrimSelection: Hashable, Sendable {
    let duration: TimeInterval
    private(set) var start: TimeInterval = 0
    private(set) var end: TimeInterval

    init(duration: TimeInterval) {
        self.duration = max(0, duration)
        end = self.duration
    }

    private var minimum: TimeInterval { min(VideoTrimmer.minimumDuration, duration) }

    var length: TimeInterval { end - start }
    var range: ClosedRange<TimeInterval> { start...max(start, end) }
    /// A tenth of a second more or less is not worth a new file.
    var isTrimmed: Bool { start > 0.05 || end < duration - 0.05 }
    /// Too short to be cut at all.
    var canTrim: Bool { duration > VideoTrimmer.minimumDuration }

    mutating func moveStart(to time: TimeInterval) { start = min(max(0, time), end - minimum) }
    mutating func moveEnd(to time: TimeInterval) { end = max(min(duration, time), start + minimum) }

    mutating func reset() {
        start = 0
        end = duration
    }

    func clamp(_ time: TimeInterval) -> TimeInterval { min(max(start, time), end) }

    // MARK: On the strip

    func x(of time: TimeInterval, width: CGFloat) -> CGFloat {
        duration > 0 ? CGFloat(time / duration) * width : 0
    }

    func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        width > 0 ? min(max(0, TimeInterval(x / width)), 1) * duration : 0
    }
}
