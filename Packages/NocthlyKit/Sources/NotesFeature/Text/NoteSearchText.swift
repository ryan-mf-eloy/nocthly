import Foundation

/// Finds the words of a search in what the list shows, ignoring case and accents like the search itself.
nonisolated enum NoteSearchText {
    static func terms(in query: String) -> [String] {
        var seen: Set<String> = []
        return query.split(whereSeparator: \.isWhitespace).map(String.init).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Where the terms appear, in order and without overlaps.
    static func matches(of terms: [String], in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for term in terms where !term.isEmpty {
            var start = text.startIndex
            while start < text.endIndex,
                  let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
                found.append(range)
                start = range.upperBound > start ? range.upperBound : text.index(after: start)
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, range in
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
    }

    /// The part of the note to show below the title: the repository's fragment when it has the match, otherwise the
    /// first line that does. Empty when the match is only in the title.
    static func excerpt(for terms: [String], snippet: String, body: String) -> String {
        let flat = snippet.split(whereSeparator: \.isNewline).compactMap(PlainLine.text).joined(separator: " ")
        if !matches(of: terms, in: flat).isEmpty { return trimmed(flat, around: terms) }
        var isTitle = true
        for line in body.split(whereSeparator: \.isNewline) {
            guard let plain = PlainLine.text(of: line) else { continue }
            if isTitle {
                isTitle = false
            } else if !matches(of: terms, in: plain).isEmpty {
                return trimmed(plain, around: terms)
            }
        }
        return ""
    }

    /// Moves the start of a long fragment near the match, so that it is visible in a narrow column.
    private static func trimmed(_ text: String, around terms: [String], lead: Int = 18) -> String {
        guard let match = matches(of: terms, in: text).first,
              let earliest = text.index(match.lowerBound, offsetBy: -lead, limitedBy: text.startIndex), earliest > text.startIndex
        else { return text }
        let start = text[earliest..<match.lowerBound].firstIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? earliest
        return "…" + text[start...].drop { $0 == "…" }
    }
}
