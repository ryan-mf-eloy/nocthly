import Foundation

/// Bold, italic, strikethrough and code, on and off.
nonisolated enum InlineFormatting {
    static func toggle(_ format: InlineFormat, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        guard !selection.isEmpty else { return toggleAtCaret(format, in: document, caret: selection.lowerBound) }
        let pieces = pieces(of: selection, in: document)
        guard let first = pieces.first, let last = pieces.last else { return nil }
        var session = EditSession(document, selection: first.range.lowerBound..<last.range.upperBound)
        let isActive = pieces.allSatisfy { covering($0, format) != nil }
        session.apply(pieces.flatMap { piece in
            if isActive, let span = covering(piece, format) { return removal(of: span, from: piece, in: document) }
            return addition(of: format, to: piece, in: document)
        })
        return session.finish()
    }

    /// Whether the whole selection has the format.
    static func isActive(_ format: InlineFormat, in document: MarkdownDocument, selection: Range<Int>) -> Bool {
        if selection.isEmpty {
            let line = document.line(at: selection.lowerBound)
            guard !line.isCode else { return false }
            if emptyPair(of: format, around: selection.lowerBound, in: document) { return true }
            return InlineScanner.scan(document.units, line.content).spans.contains {
                $0.format == format && $0.content.lowerBound <= selection.lowerBound && selection.lowerBound <= $0.content.upperBound
            }
        }
        let pieces = pieces(of: selection, in: document)
        return !pieces.isEmpty && pieces.allSatisfy { covering($0, format) != nil }
    }

    // MARK: - Caret

    private static func toggleAtCaret(_ format: InlineFormat, in document: MarkdownDocument, caret: Int) -> TextEdit? {
        let line = document.line(at: caret)
        guard !line.isCode, line.kind != .tableDelimiter, caret >= line.start + line.contentStart else { return nil }
        let units = document.units
        let marker = format.marker
        // Four asterisks alone in a line are a divider, except for someone who is about to write between them.
        if line.kind == .divider {
            let before = units.runLength(of: Unit.asterisk, before: caret, limit: line.start)
            guard before > 0, before == units.runLength(of: Unit.asterisk, at: caret, limit: line.textEnd) else { return nil }
        }
        if emptyPair(of: format, around: caret, in: document) {
            let start = caret - marker.count
            return TextEdit(start..<caret + marker.count, [], selection: start..<start)
        }
        let span = InlineScanner.scan(units, line.content).spans.last {
            $0.format == format && $0.content.lowerBound <= caret && caret <= $0.content.upperBound
        }
        if let span {
            // At the end of what was just typed, the shortcut means "done with this".
            if caret == span.content.upperBound { return .move(to: span.outer.upperBound) }
            var session = EditSession(document, selection: caret..<caret)
            session.apply([.init(span.outer.lowerBound..<span.content.lowerBound, []), .init(span.content.upperBound..<span.outer.upperBound, [])])
            return session.finish()
        }
        if let word = word(around: caret, in: units, limits: line.content) {
            let changes = addition(of: format, to: Piece(range: word, spans: []), in: document)
            var session = EditSession(document, selection: caret..<caret)
            session.apply(changes)
            return session.finish()
        }
        let inside = caret + marker.count
        return TextEdit(caret..<caret, marker + marker, selection: inside..<inside)
    }

    /// `**|**`: a pair with nothing in it is not emphasis for Markdown, but it is for whoever just asked for it.
    private static func emptyPair(of format: InlineFormat, around caret: Int, in document: MarkdownDocument) -> Bool {
        let units = document.units
        let unit = format.marker[0]
        let line = document.line(at: caret)
        let run = min(
            units.runLength(of: unit, before: caret, limit: line.start), units.runLength(of: unit, at: caret, limit: line.textEnd)
        )
        switch format {
        case .bold: return run == 2 || run == 3
        case .italic: return run == 1 || run == 3
        case .strikethrough: return run == 2
        case .code: return run == 1
        }
    }

    /// The word a caret is strictly inside of.
    static func word(around caret: Int, in units: [UInt16], limits: Range<Int>) -> Range<Int>? {
        guard caret > limits.lowerBound, caret < limits.upperBound, units[caret - 1].isWord, units[caret].isWord else { return nil }
        var lower = caret
        while lower > limits.lowerBound, units[lower - 1].isWord { lower -= 1 }
        var upper = caret
        while upper < limits.upperBound, units[upper].isWord { upper += 1 }
        return lower..<upper
    }

    // MARK: - Selection

    /// The part of a selection inside one line, or one cell of a table: emphasis cannot cross either.
    private struct Piece {
        var range: Range<Int>
        var spans: [InlineLayout.Span]
    }

    private static func pieces(of selection: Range<Int>, in document: MarkdownDocument) -> [Piece] {
        let units = document.units
        var result: [Piece] = []
        for index in document.lineIndices(in: selection) {
            let line = document.lines[index]
            guard !line.isCode, line.kind != .divider, line.kind != .tableDelimiter else { continue }
            let areas = line.isTable ? TableRow.cells(in: units, line.content) : [line.content]
            var spans: [InlineLayout.Span]?
            for area in areas {
                let part = units.trimmingBlanks(area.clamped(to: selection))
                guard !part.isEmpty else { continue }
                let found = spans ?? InlineScanner.scan(units, line.content).spans
                spans = found
                result.append(Piece(range: part, spans: found))
            }
        }
        return result
    }

    private static func covering(_ piece: Piece, _ format: InlineFormat) -> InlineLayout.Span? {
        piece.spans.first { $0.format == format && $0.outer.contains(piece.range) && $0.content.overlaps(piece.range) }
    }

    /// Grows a range until it cuts no span in two: `*a **b* c**` would mean nothing.
    private static func growing(_ range: Range<Int>, over spans: [InlineLayout.Span], where isCut: (Range<Int>, InlineLayout.Span) -> Bool) -> Range<Int> {
        var range = range
        while let span = spans.first(where: { !range.contains($0.outer) && $0.outer.overlaps(range) && isCut(range, $0) }) {
            range = min(range.lowerBound, span.outer.lowerBound)..<max(range.upperBound, span.outer.upperBound)
        }
        return range
    }

    private static func removal(of span: InlineLayout.Span, from piece: Piece, in document: MarkdownDocument) -> [EditSession.Change] {
        let units = document.units
        let opening = Array(units[span.outer.lowerBound..<span.content.lowerBound])
        let closing = Array(units[span.content.upperBound..<span.outer.upperBound])
        let part = growing(piece.range.clamped(to: span.content), over: piece.spans) { span.content.contains($1.outer) }
        let left = units.trimmingBlanks(span.content.lowerBound..<part.lowerBound)
        let right = units.trimmingBlanks(part.upperBound..<span.content.upperBound)
        var changes: [EditSession.Change] = []
        // What is outside the selection keeps the format, in a span of its own.
        if left.isEmpty {
            changes.append(.init(span.outer.lowerBound..<span.content.lowerBound, []))
        } else {
            changes.append(.init(left.upperBound..<left.upperBound, closing))
        }
        if right.isEmpty {
            changes.append(.init(span.content.upperBound..<span.outer.upperBound, []))
        } else {
            changes.append(.init(right.lowerBound..<right.lowerBound, opening))
        }
        return changes
    }

    private static func addition(of format: InlineFormat, to piece: Piece, in document: MarkdownDocument) -> [EditSession.Change] {
        let units = document.units
        let range = growing(piece.range, over: piece.spans) { range, span in
            span.format == format || !span.content.contains(range) || span.format == .code
        }
        let overlapping = piece.spans.filter { $0.format == format && $0.outer.overlaps(range) }
        var marker = format.marker
        var padding: [UInt16] = []
        if format == .code {
            // A longer fence than any inside, as the text itself may have backticks.
            var longest = 0
            var index = range.lowerBound
            while index < range.upperBound {
                let run = units.runLength(of: Unit.backtick, at: index, limit: range.upperBound)
                longest = max(longest, run)
                index += max(run, 1)
            }
            if overlapping.isEmpty, longest > 0 {
                marker = [UInt16](repeating: Unit.backtick, count: longest + 1)
                padding = [Unit.space]
            }
        }
        var changes: [EditSession.Change] = []
        for span in overlapping {
            if span.outer.lowerBound > range.lowerBound { changes.append(.init(span.outer.lowerBound..<span.content.lowerBound, [])) }
            if span.outer.upperBound < range.upperBound { changes.append(.init(span.content.upperBound..<span.outer.upperBound, [])) }
        }
        if !overlapping.contains(where: { $0.outer.lowerBound == range.lowerBound }) {
            changes.append(.init(range.lowerBound..<range.lowerBound, marker + padding))
        }
        if !overlapping.contains(where: { $0.outer.upperBound == range.upperBound }) {
            changes.append(.init(range.upperBound..<range.upperBound, padding + marker))
        }
        return changes
    }
}
