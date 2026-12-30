import Foundation

/// A piece of Markdown ready to draw. Plain values, so blocks can be compared, cached and tested.
nonisolated indirect enum MarkdownBlock: Hashable, Sendable {
    case heading(level: Int, MarkdownText)
    case paragraph(MarkdownText)
    case code(language: String?, String)
    case quote([MarkdownBlock])
    case list(MarkdownList)
    case table(MarkdownTable)
    /// Shown as a link: loading an image picked by a model or a server could leak data in its address.
    case image(alt: String, url: URL?)
    case rule
}

nonisolated struct MarkdownText: Hashable, Sendable {
    var runs: [MarkdownRun]
    var plain: String { runs.map(\.text).joined() }
    var isEmpty: Bool { runs.allSatisfy(\.text.isEmpty) }
}

/// Text with one look.
nonisolated struct MarkdownRun: Hashable, Sendable {
    struct Style: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let bold = Style(rawValue: 1)
        static let italic = Style(rawValue: 2)
        static let strikethrough = Style(rawValue: 4)
        static let code = Style(rawValue: 8)
    }

    var text: String
    var style: Style = []
    var link: URL?
}

nonisolated struct MarkdownList: Hashable, Sendable {
    struct Item: Hashable, Sendable {
        /// `nil` when the item is not a task.
        var isChecked: Bool?
        var blocks: [MarkdownBlock]
    }

    /// Number of the first item; `nil` for bullets.
    var start: Int?
    var items: [Item]
}

nonisolated struct MarkdownTable: Hashable, Sendable {
    enum Alignment: Hashable, Sendable { case leading, center, trailing }

    var alignments: [Alignment]
    var header: [MarkdownText]
    /// Every row has as many cells as the header.
    var rows: [[MarkdownText]]
}

/// Which addresses may leave the app from text written by a model, a server or another person.
public nonisolated enum LinkPolicy {
    public static let allowedSchemes: Set<String> = ["https", "http", "mailto"]

    public static func allows(_ url: URL) -> Bool {
        url.scheme.map { allowedSchemes.contains($0.lowercased()) } ?? false
    }

    /// Splits text around bare web addresses.
    static func split(_ text: String) -> [(text: String, link: URL?)] {
        guard text.contains("://") else { return [(text, nil)] }
        var pieces: [(text: String, link: URL?)] = []
        var rest = text[...]
        while let range = nextAddress(in: rest) {
            if range.lowerBound > rest.startIndex { pieces.append((String(rest[..<range.lowerBound]), nil)) }
            let address = String(rest[range])
            pieces.append((address, URL(string: address)))
            rest = rest[range.upperBound...]
        }
        if !rest.isEmpty { pieces.append((String(rest), nil)) }
        return pieces
    }

    private static func nextAddress(in text: Substring) -> Range<Substring.Index>? {
        let starts = ["https://", "http://"].compactMap { text.range(of: $0)?.lowerBound }
        guard let start = starts.min() else { return nil }
        var end = text[start...].firstIndex { $0.isWhitespace || "<>\"`".contains($0) } ?? text.endIndex
        // Punctuation at the end belongs to the sentence, and a closing bracket to the text around the address.
        while end > start {
            let last = text.index(before: end)
            let character = text[last]
            let isUnopenedBracket = character == ")" && !text[start..<last].contains("(")
            guard ".,;:!?'*_".contains(character) || isUnopenedBracket else { break }
            end = last
        }
        let schemeLength = text[start...].hasPrefix("https") ? 8 : 7
        guard text.distance(from: start, to: end) > schemeLength else { return nil }
        return start..<end
    }
}
