import Foundation

/// What a line leaves open for the next one.
nonisolated enum BlockState: Hashable, Sendable {
    case text
    case code(Fence)
    /// The next line is the `| --- |` of a table.
    case tableHeader
    case table

    struct Fence: Hashable, Sendable {
        var unit: UInt16
        var length: Int
        var quoteDepth: Int
        var language: CodeLanguage?
        /// A comment or string of the code that is still open.
        var carry: CodeCarry = .none
    }
}

/// One paragraph of the source and what it is in Markdown.
nonisolated struct MarkdownLine: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case blank, paragraph
        case heading(Int)
        case item(ListItem)
        case divider
        case fenceOpen, code, fenceClose
        case tableHeader, tableDelimiter, tableRow
    }

    struct ListItem: Hashable, Sendable {
        /// `nil` for a bullet.
        var number: Int?
        /// `nil` when it is not a task.
        var isDone: Bool?
    }

    /// Position of the first character in the document.
    var start = 0
    var textLength = 0
    /// 0 for the last line, 2 for CRLF.
    var breakLength = 0

    var kind = Kind.blank
    var quoteDepth = 0
    // The next three count from `start`.
    /// After the `>` markers.
    var quoteEnd = 0
    /// After the indentation.
    var markerStart = 0
    /// Where the text itself begins, after `#`, `-`, `1.` or `- [ ]`.
    var contentStart = 0
    var entry = BlockState.text
    var exit = BlockState.text

    var length: Int { textLength + breakLength }
    /// Without the line break.
    var textEnd: Int { start + textLength }
    /// With the line break.
    var end: Int { start + length }
    var content: Range<Int> { start + contentStart..<textEnd }
    var indent: Int { markerStart - quoteEnd }
    /// From the text's margin to the item's own text, the indentation its children need.
    var contentIndent: Int { contentStart - quoteEnd }

    var item: ListItem? { if case .item(let item) = kind { item } else { nil } }
    var headingLevel: Int? { if case .heading(let level) = kind { level } else { nil } }

    var isCode: Bool {
        switch kind {
        case .fenceOpen, .code, .fenceClose: true
        default: false
        }
    }

    var isTable: Bool {
        switch kind {
        case .tableHeader, .tableDelimiter, .tableRow: true
        default: false
        }
    }
}

/// Reads one line at a time. It is a pure function of the line, the one after it and what came open from above.
nonisolated enum LineScanner {
    /// Fills in everything but the position and the length of `line`.
    static func scan(_ line: inout MarkdownLine, in units: [UInt16], next: Range<Int>?, entry: BlockState) {
        line.entry = entry
        if case .code(let fence) = entry, scanCode(&line, in: units, fence: fence) { return }

        let start = line.start
        let limit = line.textEnd
        let quote = quotePrefix(in: units, from: start, limit: limit)
        let marker = units.skippingBlanks(from: quote.end, limit: limit)
        line.quoteDepth = quote.depth
        line.quoteEnd = quote.end - start
        line.markerStart = marker - start
        line.contentStart = marker - start
        line.exit = .text
        line.kind = .paragraph

        guard marker < limit else {
            line.kind = .blank
            return
        }
        if entry == .tableHeader {
            line.kind = .tableDelimiter
            line.exit = .table
            return
        }
        let unit = units[marker]
        if unit == Unit.hash, let content = heading(in: units, from: marker, limit: limit) {
            line.kind = .heading(content.level)
            line.contentStart = content.start - start
        } else if unit == Unit.backtick || unit == Unit.tilde, var fence = openingFence(in: units, from: marker, limit: limit) {
            fence.quoteDepth = quote.depth
            line.kind = .fenceOpen
            line.exit = .code(fence)
        } else if isDivider(in: units, from: marker, limit: limit) {
            line.kind = .divider
        } else if let item = listItem(in: units, from: marker, limit: limit) {
            line.kind = .item(item.item)
            line.contentStart = item.content - start
        } else if entry == .table, TableRow.hasPipe(in: units, marker..<limit) {
            line.kind = .tableRow
            line.exit = .table
        } else if let next, isTableHeader(in: units, marker..<limit, next: next, quoteDepth: quote.depth) {
            line.kind = .tableHeader
            line.exit = .tableHeader
        }
    }

    /// - Returns: false when the line is outside the block, because the quote around it ended.
    private static func scanCode(_ line: inout MarkdownLine, in units: [UInt16], fence: BlockState.Fence) -> Bool {
        let limit = line.textEnd
        let quote = quotePrefix(in: units, from: line.start, limit: limit, maximumDepth: fence.quoteDepth)
        guard quote.depth == fence.quoteDepth else { return false }
        line.quoteDepth = quote.depth
        line.quoteEnd = quote.end - line.start
        line.markerStart = line.quoteEnd
        line.contentStart = line.quoteEnd

        let marker = units.skippingBlanks(from: quote.end, limit: limit)
        let run = marker < limit ? units.runLength(of: fence.unit, at: marker, limit: limit) : 0
        if run >= fence.length, units.skippingBlanks(from: marker + run, limit: limit) == limit {
            line.kind = .fenceClose
            line.exit = .text
            return true
        }
        var open = fence
        open.carry = fence.language?.carry(after: units, quote.end..<limit, from: fence.carry) ?? .none
        line.kind = .code
        line.exit = .code(open)
        return true
    }

    static func quotePrefix(
        in units: [UInt16], from start: Int, limit: Int, maximumDepth: Int = .max
    ) -> (depth: Int, end: Int) {
        var depth = 0
        var end = start
        while depth < maximumDepth {
            let marker = units.skippingBlanks(from: end, limit: limit)
            guard marker < limit, units[marker] == Unit.greaterThan, marker - end <= 3 else { break }
            depth += 1
            end = marker + 1
            if end < limit, units[end].isBlank { end += 1 }
        }
        return (depth, end)
    }

    private static func heading(in units: [UInt16], from marker: Int, limit: Int) -> (level: Int, start: Int)? {
        let level = units.runLength(of: Unit.hash, at: marker, limit: limit)
        let after = marker + level
        guard level <= 6, after == limit || units[after].isBlank else { return nil }
        return (level, units.skippingBlanks(from: after, limit: limit))
    }

    private static func openingFence(in units: [UInt16], from marker: Int, limit: Int) -> BlockState.Fence? {
        let unit = units[marker]
        let length = units.runLength(of: unit, at: marker, limit: limit)
        guard length >= 3 else { return nil }
        let info = units.trimmingBlanks(marker + length..<limit)
        // "```code```" on one line is inline code.
        if unit == Unit.backtick, units[info].contains(Unit.backtick) { return nil }
        let name = units[info].prefix { !$0.isWhitespace && $0 != Unit.openBrace && $0 != Unit.comma }
        return BlockState.Fence(
            unit: unit, length: length, quoteDepth: 0,
            language: name.isEmpty ? nil : CodeLanguage.named(String(decoding: name, as: UTF16.self))
        )
    }

    private static func isDivider(in units: [UInt16], from marker: Int, limit: Int) -> Bool {
        let unit = units[marker]
        guard unit == Unit.hyphen || unit == Unit.asterisk || unit == Unit.underscore else { return false }
        var count = 0
        for index in marker..<limit {
            if units[index] == unit { count += 1 } else if !units[index].isBlank { return false }
        }
        return count >= 3
    }

    private static func listItem(in units: [UInt16], from marker: Int, limit: Int) -> (item: MarkdownLine.ListItem, content: Int)? {
        var item = MarkdownLine.ListItem()
        var end = marker
        if [Unit.hyphen, Unit.asterisk, Unit.plus].contains(units[marker]) {
            end += 1
        } else {
            var number = 0
            while end < limit, end - marker < 9, units[end].isDigit {
                number = number * 10 + Int(units[end] - Unit.zero)
                end += 1
            }
            guard end > marker, end < limit, units[end] == Unit.period || units[end] == Unit.closeParenthesis else { return nil }
            item.number = number
            end += 1
        }
        guard end < limit, units[end].isBlank else { return nil }
        var content = units.skippingBlanks(from: end, limit: Swift.min(limit, end + 4))
        if content < limit, units[content].isBlank { content = end + 1 }

        if content + 2 < limit, units[content] == Unit.openBracket, units[content + 2] == Unit.closeBracket,
           content + 3 == limit || units[content + 3].isBlank {
            let mark = units[content + 1]
            if mark == Unit.space || mark == Unit.lowercaseX || mark == Unit.uppercaseX {
                item.isDone = mark != Unit.space
                content = Swift.min(content + 4, limit)
            }
        }
        return (item, content)
    }

    private static func isTableHeader(in units: [UInt16], _ range: Range<Int>, next: Range<Int>, quoteDepth: Int) -> Bool {
        guard TableRow.hasPipe(in: units, range) else { return false }
        let quote = quotePrefix(in: units, from: next.lowerBound, limit: next.upperBound)
        guard quote.depth == quoteDepth,
              let columns = TableRow.alignments(in: units, quote.end..<next.upperBound) else { return false }
        return columns.count == TableRow.cells(in: units, range).count
    }
}
