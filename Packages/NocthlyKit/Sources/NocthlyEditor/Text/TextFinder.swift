import Foundation

/// The matches of a search and the one being looked at. Case and accents do not matter.
nonisolated struct TextFinder: Hashable, Sendable {
    private(set) var query = ""
    private(set) var matches: [Range<Int>] = []
    private(set) var current: Int?

    /// Searches again.
    /// - Parameter position: the current match becomes the first one from here on.
    mutating func search(_ query: String, in text: String, from position: Int) {
        self.query = query
        matches = Self.ranges(of: query, in: text)
        current = matches.isEmpty ? nil : matches.firstIndex { $0.upperBound > position } ?? 0
    }

    mutating func move(by step: Int) {
        guard let current, !matches.isEmpty else { return }
        self.current = (current + step + matches.count) % matches.count
    }

    /// Forgets the positions and keeps the words.
    mutating func clear() {
        matches = []
        current = nil
    }

    var currentMatch: Range<Int>? { current.map { matches[$0] } }

    /// From the first match to the last.
    var span: Range<Int>? {
        guard let first = matches.first, let last = matches.last else { return nil }
        return first.lowerBound..<last.upperBound
    }

    /// Where the highlights are not what they were. Going from one match to another only touches those two.
    func changes(since old: TextFinder) -> [Range<Int>] {
        let ranges = matches == old.matches ? current == old.current ? [] : [old.currentMatch, currentMatch] : [old.span, span]
        return ranges.compactMap(\.self)
    }

    /// The matches that touch a line. They are in order, so a long list costs little.
    func matches(in range: Range<Int>) -> [Range<Int>] {
        var lower = 0
        var upper = matches.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if matches[middle].upperBound <= range.lowerBound { lower = middle + 1 } else { upper = middle }
        }
        return Array(matches[lower...].prefix { $0.lowerBound < range.upperBound })
    }

    /// Replaces the current match. The caret stays after it, so that searching again finds the next one.
    func replacingCurrent(with replacement: String) -> TextEdit? {
        guard let match = currentMatch else { return nil }
        let caret = match.lowerBound + replacement.utf16.count
        return TextEdit(match, replacement, selection: caret..<caret)
    }

    func replacingAll(with replacement: String, in units: [UInt16], selection: Range<Int>) -> TextEdit? {
        guard let first = matches.first, let last = matches.last else { return nil }
        let new = Array(replacement)
        var result: [UInt16] = []
        var position = first.lowerBound
        for match in matches {
            result += units[position..<match.lowerBound]
            result += new
            position = match.upperBound
        }
        let changes = matches.map { EditSession.Change($0, new) }
        let caret = EditSession.map(selection.lowerBound, through: changes, staysBefore: true)
        return TextEdit(first.lowerBound..<last.upperBound, result, selection: caret..<caret)
    }

    static func ranges(of query: String, in text: String) -> [Range<Int>] {
        guard !query.isEmpty else { return [] }
        let string = text as NSString
        var result: [Range<Int>] = []
        var rest = NSRange(location: 0, length: string.length)
        while rest.length > 0 {
            let found = string.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: rest)
            guard found.location != NSNotFound, found.length > 0 else { break }
            result.append(Range(found))
            let next = found.location + found.length
            rest = NSRange(location: next, length: string.length - next)
        }
        return result
    }
}
