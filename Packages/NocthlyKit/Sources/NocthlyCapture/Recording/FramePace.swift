import CoreMedia

/// Which times the picture of a recording gets. ScreenCaptureKit sends a frame only when something changed, so a screen
/// that stands still would leave the picture behind the sound, and all of that time out of what a crash leaves.
struct FramePace {
    /// How long a frame stands before it is written again.
    static let limit = CMTime(value: 1, timescale: 1)
    /// How far behind the sound a new frame may arrive.
    static let delay = CMTime(value: 1, timescale: 2)

    private(set) var last: CMTime?

    /// Whether a new frame can be written at its time. Never backwards, and never twice at the same moment.
    mutating func takes(_ time: CMTime) -> Bool {
        if let last, time <= last { return false }
        last = time
        return true
    }

    /// When to write the last frame again, now that everything up to `now` has arrived.
    mutating func repeats(at now: CMTime) -> CMTime? {
        guard let last else { return nil }
        let time = now - Self.delay
        guard time - last >= Self.limit else { return nil }
        self.last = time
        return time
    }
}
