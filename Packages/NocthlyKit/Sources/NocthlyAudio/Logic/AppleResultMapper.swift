import Foundation
import NocthlyCore

/// Maps an analyzer's results to transcript events on the meeting's clock.
struct AppleResultMapper: Sendable {
    let source: AudioSource
    private var phrases = SpeechPhrases()
    private var isShowingVolatile = false

    init(source: AudioSource) { self.source = source }

    /// - Parameters:
    ///   - settledUntil: nothing before it changes after this result.
    ///   - origin: meeting time of the analyzer's first sample.
    mutating func events(
        text: String, start: TimeInterval, end: TimeInterval, isFinal: Bool, settledUntil: TimeInterval, origin: TimeInterval
    ) -> [TranscriptEvent] {
        events(for: phrases.take(text, from: start, to: end, isFinal: isFinal, settledUntil: settledUntil), origin: origin)
    }

    /// The analyzer was asked for its final word up to `time`, and gave it.
    mutating func settle(until time: TimeInterval, origin: TimeInterval) -> [TranscriptEvent] {
        events(for: phrases.settle(until: time), origin: origin)
    }

    /// The analyzer is done.
    mutating func settleAll(origin: TimeInterval) -> [TranscriptEvent] { events(for: phrases.settleAll(), origin: origin) }

    private mutating func events(for change: SpeechPhrases.Change?, origin: TimeInterval) -> [TranscriptEvent] {
        guard let change else { return [] }
        var events = change.settled.map { event($0, isFinal: true, origin: origin) }
        if let open = change.open {
            events.append(event(open, isFinal: false, origin: origin))
        } else if events.isEmpty, isShowingVolatile {
            // A guess that turned out to be noise: an empty volatile event takes it off the screen.
            events.append(event(.init(text: "", start: 0, end: 0), isFinal: false, origin: origin))
        }
        isShowingVolatile = change.open != nil
        return events
    }

    private func event(_ phrase: SpeechPhrases.Phrase, isFinal: Bool, origin: TimeInterval) -> TranscriptEvent {
        TranscriptEvent(source: source, text: phrase.text, start: origin + phrase.start, end: origin + phrase.end, isFinal: isFinal)
    }
}
