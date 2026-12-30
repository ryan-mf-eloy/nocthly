import Foundation
import NocthlyCore

/// Maps an analyzer's results to transcript events on the meeting's clock.
struct AppleResultMapper: Sendable {
    let source: AudioSource
    private var isShowingVolatile = false

    init(source: AudioSource) { self.source = source }

    /// - Parameter origin: meeting time of the analyzer's first sample.
    /// - Returns: `nil` when there is nothing to show or to clear.
    mutating func event(
        text: String, start: TimeInterval, end: TimeInterval, isFinal: Bool, origin: TimeInterval
    ) -> TranscriptEvent? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = start.isFinite ? max(0, start) : 0
        let range = (start: origin + start, end: origin + (end.isFinite ? max(start, end) : start))
        if text.isEmpty {
            // A guess that turned out to be noise: an empty volatile event takes it off the screen.
            guard isShowingVolatile else { return nil }
            isShowingVolatile = false
            return TranscriptEvent(source: source, text: "", start: range.start, end: range.end, isFinal: false)
        }
        isShowingVolatile = !isFinal
        return TranscriptEvent(source: source, text: text, start: range.start, end: range.end, isFinal: isFinal)
    }
}
