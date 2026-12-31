import Foundation

/// Puts in order the results of a recogniser that rewrites what it said: what stays for good, and what may still change.
///
/// Such a recogniser sends a guess, corrects it, and at some point says up to where nothing changes any more. A guess
/// that turned out right may never come again as a final result, so it has to be kept until then.
public struct SpeechPhrases: Sendable {
    public struct Phrase: Hashable, Sendable {
        public var text: String
        public var start: TimeInterval
        public var end: TimeInterval

        public init(text: String, start: TimeInterval, end: TimeInterval) {
            self.text = text
            self.start = start
            self.end = end
        }
    }

    public struct Change: Hashable, Sendable {
        /// Said for good since the last change, in order.
        public var settled: [Phrase]
        /// All that may still change. `nil` when there is nothing.
        public var open: Phrase?
    }

    /// Ranges of neighbours can overlap by a rounding error.
    private static let tolerance: TimeInterval = 0.05

    private var open: [Phrase] = []
    private var settledEnd: TimeInterval = 0

    public init() {}

    /// - Parameter settledUntil: nothing before it changes after this result.
    /// - Returns: `nil` when nothing on screen changes.
    public mutating func take(
        _ text: String, from start: TimeInterval, to end: TimeInterval, isFinal: Bool, settledUntil: TimeInterval
    ) -> Change? {
        let isTimed = start.isFinite && end.isFinite
        let start = start.isFinite ? max(0, start) : settledEnd
        let end = end.isFinite ? max(start, end) : max(start, open.last?.end ?? start)
        // It was already said for good.
        if isTimed, end > 0, end <= settledEnd { return nil }

        let before = joined
        open.removeAll { min($0.end, end) - max($0.start, start) > Self.tolerance || $0.start == start }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            let index = open.firstIndex { $0.start > start } ?? open.endIndex
            open.insert(Phrase(text: text, start: start, end: end), at: index)
        }
        let limit = settledUntil.isFinite ? settledUntil : 0
        return settle(until: isFinal ? max(end, limit) : limit, isFinal: isFinal, from: before)
    }

    /// Nothing before `time` changes any more, although no result said so.
    public mutating func settle(until time: TimeInterval) -> Change? { settle(until: time, isFinal: false, from: joined) }

    /// No more results come.
    public mutating func settleAll() -> Change? { settle(until: .infinity, isFinal: true, from: joined) }

    private mutating func settle(until time: TimeInterval, isFinal: Bool, from before: Phrase?) -> Change? {
        // A guess without times starts where the settled text ends, and is not part of it.
        let settled = Array(open.prefix { $0.end <= time + Self.tolerance && (isFinal || $0.start < time) })
        open.removeFirst(settled.count)
        settledEnd = max(settledEnd, settled.last?.end ?? 0)
        let after = joined
        return settled.isEmpty && after == before ? nil : Change(settled: settled, open: after)
    }

    private var joined: Phrase? {
        guard let first = open.first, let last = open.last else { return nil }
        return Phrase(text: open.map(\.text).joined(separator: " "), start: first.start, end: last.end)
    }
}
