import Foundation
import NocthlyCore

/// Something of the person's that has the words they typed.
nonisolated struct HomeResult: Hashable, Identifiable, Sendable {
    var item: RecentItem
    /// The part of the text with the words, when the title does not have them all.
    var excerpt: String?
    var id: UUID { item.id }
}

/// Looks for words in titles and texts, ignoring case and accents.
nonisolated enum HomeSearch {
    /// More would push what the person came for out of sight.
    static let limit = 5
    /// How far back titles are looked at. What has an index of its own is searched whole.
    static let reach = 300

    static func words(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// - Parameter text: what the thing says, besides its title.
    /// - Returns: `nil` when some word is nowhere.
    static func result(_ item: RecentItem, text: String = "", words: [String]) -> HomeResult? {
        guard !words.isEmpty else { return nil }
        let missing = words.filter { range(of: $0, in: item.title) == nil }
        if missing.isEmpty { return HomeResult(item: item) }
        guard missing.allSatisfy({ range(of: $0, in: text) != nil }) else { return nil }
        return HomeResult(item: item, excerpt: excerpt(of: text, around: missing[0]))
    }

    /// Titles first, newest first, each thing once.
    static func best(_ results: [HomeResult]) -> [HomeResult] {
        var seen: Set<UUID> = []
        return Array(
            results
                .sorted { ($0.excerpt == nil ? 1 : 0, $0.item.date) > ($1.excerpt == nil ? 1 : 0, $1.item.date) }
                .filter { seen.insert($0.id).inserted }
                .prefix(limit)
        )
    }

    /// Where the words are, in order and without overlaps, to make them stand out.
    static func ranges(of words: [String], in text: String) -> [Range<String.Index>] {
        words.compactMap { range(of: $0, in: text) }.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { found, range in
            if let last = found.last, range.lowerBound < last.upperBound {
                found[found.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                found.append(range)
            }
        }
    }

    /// One line that starts a little before the word.
    static func excerpt(of text: String, around word: String) -> String {
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let match = range(of: word, in: flat) else { return String(flat.prefix(120)) }
        guard let earliest = flat.index(match.lowerBound, offsetBy: -24, limitedBy: flat.startIndex), earliest > flat.startIndex
        else { return String(flat.prefix(120)) }
        let start = flat[earliest..<match.lowerBound].firstIndex(of: " ").map { flat.index(after: $0) } ?? earliest
        return "…" + flat[start...].prefix(120)
    }

    private static func range(of word: String, in text: String) -> Range<String.Index>? {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive])
    }
}
