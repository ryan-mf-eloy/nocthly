import Foundation

/// The text being typed after `/` or `[[`.
nonisolated struct TriggerQuery: Hashable, Sendable {
    /// Where the `/` or the `[[` begins.
    var start: Int
    /// Everything that choosing an entry replaces.
    var range: Range<Int>
    var text: String
}

nonisolated enum SlashTrigger {
    static let maximumLength = 24

    /// Whether a `/` just typed before the caret opens the menu: at the start of a line or after a space.
    static func opens(in document: MarkdownDocument, caret: Int) -> Bool {
        let line = document.line(at: caret)
        guard !line.isCode, caret > line.start, document.units[caret - 1] == Unit.slash else { return false }
        guard caret - 1 > line.start, !document.units[caret - 2].isWhitespace else { return true }
        return caret - 1 == line.start + line.contentStart
    }

    /// The query of a menu opened at `start`, or `nil` when the caret has left it.
    static func query(in document: MarkdownDocument, start: Int, caret: Int) -> TriggerQuery? {
        let units = document.units
        guard start < caret, caret <= units.count, units[start] == Unit.slash, caret - start - 1 <= maximumLength,
              document.lineIndex(at: start) == document.lineIndex(at: caret) else { return nil }
        let text = units.string(start + 1..<caret)
        return text.hasPrefix(" ") ? nil : TriggerQuery(start: start, range: start..<caret, text: text)
    }
}

nonisolated enum LinkTrigger {
    static let maximumLength = 120

    /// The note link the caret is writing. The `]]` after the caret, if any, is part of what gets replaced.
    static func query(in document: MarkdownDocument, caret: Int) -> TriggerQuery? {
        let units = document.units
        let line = document.line(at: caret)
        guard !line.isCode, caret - line.start >= 2 else { return nil }
        var start = caret
        while start > line.start, caret - start <= maximumLength {
            let unit = units[start - 1]
            if unit == Unit.closeBracket { return nil }
            if unit == Unit.openBracket { break }
            start -= 1
        }
        guard start - 2 >= line.start, units[start - 1] == Unit.openBracket, units[start - 2] == Unit.openBracket else { return nil }
        let isInsideCode = InlineScanner.scan(units, line.content).spans.contains { $0.format == .code && $0.outer.contains(caret - 1) }
        guard !isInsideCode else { return nil }
        // The rest of the title goes too when the link was already closed.
        var end = caret
        while end < line.textEnd, units[end] != Unit.openBracket, units[end] != Unit.closeBracket { end += 1 }
        let isClosed = end + 1 < line.textEnd && units[end] == Unit.closeBracket && units[end + 1] == Unit.closeBracket
        return TriggerQuery(start: start - 2, range: start - 2..<(isClosed ? end + 2 : caret), text: units.string(start..<caret))
    }

    static func edit(linking title: String, for query: TriggerQuery) -> TextEdit {
        // Brackets and line breaks would end the link.
        let clean = title.replacing("[", with: "(").replacing("]", with: ")").split(whereSeparator: \.isNewline).joined(separator: " ")
        let link = "[[\(clean)]]"
        let caret = query.range.lowerBound + link.utf16.count
        return TextEdit(query.range, link, selection: caret..<caret)
    }
}
