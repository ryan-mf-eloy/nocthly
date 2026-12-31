import Foundation

/// What a person typed in a search field, made safe for FTS5.
///
/// Every word must be present, in any order; each one also matches longer words that start with it.
struct SearchQuery: Hashable, Sendable {
    /// `nil` when there is nothing the index can find, e.g. only emoji.
    private(set) var pattern: String?
    /// Finds what has any of the words, for a question instead of the words of something. `nil` when it would find the same.
    private(set) var loosePattern: String?
    /// Emoji and other symbols. The index skips them, so they are looked up in the text itself.
    private(set) var symbols: [String] = []

    private static let maximumWords = 32

    /// - Parameter findsPunctuation: a word made only of it, e.g. "=>", also has to be there. Otherwise it is skipped.
    init(_ text: String, findsPunctuation: Bool = false) {
        var terms: [String] = [], telling: [String] = []
        for word in text.split(whereSeparator: { $0.isWhitespace || $0.isControl }).prefix(Self.maximumWords) {
            let hasTerm = word.unicodeScalars.contains(where: \.isIndexed)
            // Inside quotes nothing is an operator, and "foo-bar" means foo followed by bar.
            if hasTerm {
                let term = "\"\(word.replacing("\"", with: "\"\""))\"", length = word.unicodeScalars.count(where: \.isIndexed)
                terms.append(term + "*")
                // "de" and "of" are in every text, and "TI" begins too many words.
                if length > 3 {
                    telling.append(term + "*")
                } else if length > 1, word.contains(where: { $0.isUppercase || $0.isNumber }) {
                    telling.append(term)
                }
            }
            var marks = word.compactMap(\.searchableSymbol)
            if findsPunctuation, !hasTerm, marks.isEmpty { marks = [String(word)] }
            for symbol in marks where !symbols.contains(symbol) { symbols.append(symbol) }
        }
        if !terms.isEmpty { pattern = terms.joined(separator: " ") }
        if telling.isEmpty { telling = terms }
        if terms.count > 1, !telling.isEmpty { loosePattern = telling.joined(separator: " OR ") }
    }

    var isEmpty: Bool { pattern == nil && symbols.isEmpty }

    /// SQL conditions for `symbols` on a column, to follow a WHERE clause that is never empty.
    func symbolConditions(on column: String) -> String {
        symbols.map { _ in " AND instr(\(column), ?) > 0" }.joined()
    }

    /// The part of `text` around the first symbol, for results the index knows nothing about.
    func excerpt(of text: String) -> String {
        let match = symbols.lazy.compactMap { text.range(of: $0) }.first?.lowerBound ?? text.startIndex
        let start = text.index(match, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(match, offsetBy: 80, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
    }
}

private extension Character {
    var isControl: Bool { unicodeScalars.contains { $0.properties.generalCategory == .control } }

    var searchableSymbol: String? {
        guard unicodeScalars.first?.properties.generalCategory == .otherSymbol else { return nil }
        // "❤️" and "❤" are the same thing to whoever is searching.
        let scalars = unicodeScalars.last == "\u{FE0F}" ? Substring.UnicodeScalarView(unicodeScalars.dropLast()) : Substring(String(self)).unicodeScalars
        return String(scalars)
    }
}

private extension Unicode.Scalar {
    /// Matches the token characters of FTS5's `unicode61`: letters, numbers and private use.
    var isIndexed: Bool {
        switch properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber, .privateUse: true
        default: false
        }
    }
}
