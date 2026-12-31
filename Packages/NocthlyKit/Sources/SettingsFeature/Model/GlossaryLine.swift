import Foundation

/// A term and what it means, written in one line: "OKR: goals of the quarter".
nonisolated struct GlossaryLine: Equatable, Sendable {
    static let longestTerm = 60
    static let longestMeaning = 240

    let term: String
    let meaning: String

    /// `nil` when there is no term in it.
    init?(_ text: String) {
        let separator = [":", "=", " – ", " — ", " - "].compactMap { text.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
        term = String(Self.tidy(text[..<(separator?.lowerBound ?? text.endIndex)]).prefix(Self.longestTerm))
        meaning = String(Self.tidy(text[(separator?.upperBound ?? text.endIndex)...]).prefix(Self.longestMeaning))
        if term.isEmpty { return nil }
    }

    static func isSame(_ first: String, _ second: String) -> Bool {
        tidy(first[...]).compare(tidy(second[...]), options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private static func tidy(_ text: Substring) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
