import Foundation

/// Holds finished utterances until it is known who said them. Speakers arrive a few seconds after the words.
struct UtteranceQueue: Sendable {
    /// Longer than the diarizer's latency; past it the text goes out without a name.
    static let patience: TimeInterval = 8

    private(set) var waiting: [Utterance] = []

    mutating func add(_ utterances: [Utterance]) { waiting += utterances }

    /// Utterances to deliver now, in order.
    mutating func take(speakersKnownUntil known: TimeInterval, listenedUntil now: TimeInterval) -> [Utterance] {
        let count = waiting.prefix { $0.end <= known || now - $0.end >= Self.patience }.count
        defer { waiting.removeFirst(count) }
        return Array(waiting.prefix(count))
    }

    mutating func takeAll() -> [Utterance] {
        defer { waiting = [] }
        return waiting
    }
}
