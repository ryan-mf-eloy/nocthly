import Foundation

/// Return, Tab and Backspace in lists, quotes and code. `nil` means that the key does what it always does.
nonisolated enum ListEditing {
    // MARK: - Return

    static func newline(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        var session = EditSession(document, selection: selection)
        if !selection.isEmpty { session.apply([.init(selection, [])]) }
        let caret = session.selection.lowerBound
        let index = session.document.lineIndex(at: caret)
        let line = session.document.lines[index]

        let isHandled = switch line.kind {
        case .fenceOpen, .code, .fenceClose: breakCode(&session, line: line, index: index)
        case .tableHeader, .tableDelimiter, .tableRow: TableEditing.addRow(&session, after: index)
        case .item: breakItem(&session, line: line, index: index)
        default: line.quoteDepth > 0 && breakQuote(&session, line: line)
        }
        return isHandled ? session.finish() : nil
    }

    private static func breakItem(_ session: inout EditSession, line: MarkdownLine, index: Int) -> Bool {
        guard let item = line.item, session.selection.lowerBound >= line.start + line.contentStart else { return false }
        let units = session.document.units
        if units.trimmingBlanks(line.content).isEmpty {
            // An empty item goes up one level, and leaves the list from the first one.
            if line.indent > 0, let edit = shift(in: session.document, selection: session.selection, deeper: false) {
                session.apply([.init(edit.range, edit.replacement)])
                session.selection = edit.selection
            } else {
                session.apply([.init(line.start + line.quoteEnd..<line.textEnd, [])])
                renumber(&session, around: index)
            }
            return true
        }
        var marker = Array(units[line.start..<line.start + line.markerStart])
        if let number = item.number {
            marker += Array("\(number + 1)")
            marker.append(units[numberEnd(of: line, in: units)])
        } else {
            marker.append(units[line.start + line.markerStart])
        }
        marker.append(Unit.space)
        if item.isDone != nil { marker += Array("[ ] ") }

        let caret = session.selection.lowerBound
        let rest = units.skippingBlanks(from: caret, limit: line.textEnd)
        let new = session.document.lineBreak + marker
        session.apply([.init(caret..<rest, new)])
        session.selection = caret + new.count..<caret + new.count
        renumber(&session, around: index + 1)
        return true
    }

    private static func breakQuote(_ session: inout EditSession, line: MarkdownLine) -> Bool {
        let units = session.document.units
        let caret = session.selection.lowerBound
        guard caret >= line.start + line.quoteEnd else { return false }
        if units.trimmingBlanks(line.content).isEmpty {
            session.apply([.init(lastQuoteMarker(of: line, in: units).lowerBound..<line.textEnd, [])])
        } else {
            session.apply([.init(caret..<caret, session.document.lineBreak + quotePrefix(of: line, in: units))])
        }
        return true
    }

    private static func breakCode(_ session: inout EditSession, line: MarkdownLine, index: Int) -> Bool {
        let units = session.document.units
        let caret = session.selection.lowerBound
        let quote = quotePrefix(of: line, in: units)
        let lineBreak = session.document.lineBreak
        if line.kind == .fenceOpen, caret == line.textEnd, case .code(let fence) = line.exit,
           let block = session.document.codeBlock(around: index), session.document.lines[block.upperBound].kind != .fenceClose {
            let indent = Array(units[line.start + line.quoteEnd..<line.start + line.markerStart])
            let closing = [UInt16](repeating: fence.unit, count: fence.length)
            session.apply([.init(caret..<caret, lineBreak + quote + lineBreak + quote + indent + closing)])
            let inside = caret + lineBreak.count + quote.count
            session.selection = inside..<inside
            return true
        }
        guard line.kind != .fenceClose else { return line.quoteDepth > 0 && breakQuote(&session, line: line) }
        let textStart = line.start + line.quoteEnd
        let indentEnd = min(units.skippingBlanks(from: textStart, limit: line.textEnd), max(caret, textStart))
        let prefix = quote + Array(units[textStart..<indentEnd])
        guard !prefix.isEmpty else { return false }
        session.apply([.init(caret..<caret, lineBreak + prefix)])
        return true
    }

    /// A line break inside the same item, quote or paragraph.
    static func softBreak(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit {
        var session = EditSession(document, selection: selection)
        if !selection.isEmpty { session.apply([.init(selection, [])]) }
        let caret = session.selection.lowerBound
        let line = session.document.line(at: caret)
        var prefix = quotePrefix(of: line, in: session.document.units)
        if line.item != nil, caret >= line.start + line.contentStart {
            prefix += [UInt16](repeating: Unit.space, count: line.contentIndent)
        }
        session.apply([.init(caret..<caret, session.document.lineBreak + prefix)])
        return session.finish()
    }

    // MARK: - Backspace

    /// Right after a marker, Backspace removes the marker in one go.
    static func deleteBackward(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        guard selection.isEmpty else { return nil }
        let index = document.lineIndex(at: selection.lowerBound)
        let line = document.lines[index]
        let offset = selection.lowerBound - line.start
        guard offset > 0, offset == line.contentStart, !line.isCode, !line.isTable else { return nil }

        var session = EditSession(document, selection: selection)
        switch line.kind {
        case .item:
            if line.indent > 0, let edit = shift(in: document, selection: selection, deeper: false) { return edit }
            session.apply([.init(line.start + line.quoteEnd..<line.start + line.contentStart, [])])
            renumber(&session, around: index)
        case .heading:
            session.apply([.init(line.start + line.markerStart..<line.start + line.contentStart, [])])
        default:
            guard line.quoteDepth > 0, offset == line.quoteEnd else { return nil }
            session.apply([.init(lastQuoteMarker(of: line, in: document.units), [])])
        }
        return session.finish()
    }

    // MARK: - Tab

    /// Moves the selected items one level in or out, together with what is nested in them.
    static func shift(in document: MarkdownDocument, selection: Range<Int>, deeper: Bool) -> TextEdit? {
        let selected = document.lineIndices(in: selection)
        if document.lines[selected].allSatisfy(\.isCode) { return shiftCode(in: document, selection: selection, lines: selected, deeper: deeper) }
        guard let first = selected.first(where: { document.lines[$0].item != nil }) else { return nil }
        let block = listBlock(around: first, in: document)
        let units = document.units
        let usesTabs = block.contains { document.lines[$0].indent > 0 && units[document.lines[$0].start + document.lines[$0].quoteEnd] == Unit.tab }

        let indent = document.lines[first].indent
        guard let target = deeper ? deeperIndent(of: first, in: document, block: block) : outerIndent(of: first, in: document, block: block),
              target != indent else { return nil }
        let step = usesTabs ? 1 : abs(target - indent)
        let filler = usesTabs ? Unit.tab : Unit.space

        let items = selected.filter { document.lines[$0].item != nil }
        let moved = items.reduce(into: Set<Int>()) { $0.formUnion(subtree(of: $1, in: document, block: block)) }
        var changes: [EditSession.Change] = []
        for index in moved.sorted() {
            let line = document.lines[index]
            let start = line.start + line.quoteEnd
            if deeper {
                if line.textLength > line.quoteEnd { changes.append(.init(start..<start, [UInt16](repeating: filler, count: step))) }
            } else {
                let blanks = units.skippingBlanks(from: start, limit: line.textEnd) - start
                if blanks > 0 { changes.append(.init(start..<start + min(step, blanks), [])) }
            }
        }
        var session = EditSession(document, selection: selection)
        session.apply(changes)
        renumber(&session, around: first, restarting: Set(items))
        return session.finish()
    }

    private static func deeperIndent(of index: Int, in document: MarkdownDocument, block: ClosedRange<Int>) -> Int? {
        let current = document.lines[index]
        var child: Int?
        for above in stride(from: index - 1, through: block.lowerBound, by: -1) {
            let line = document.lines[above]
            guard line.item != nil else { continue }
            if line.indent > current.indent { child = line.indent; continue }
            return line.indent == current.indent ? child ?? line.contentIndent : nil
        }
        // The first item has nothing to hang from. One level is as far as it goes.
        return current.indent == 0 ? current.contentIndent : nil
    }

    private static func outerIndent(of index: Int, in document: MarkdownDocument, block: ClosedRange<Int>) -> Int? {
        let current = document.lines[index].indent
        guard current > 0 else { return nil }
        for above in stride(from: index - 1, through: block.lowerBound, by: -1) {
            let line = document.lines[above]
            if line.item != nil, line.indent < current { return line.indent }
        }
        return 0
    }

    /// An item and everything indented under it.
    private static func subtree(of index: Int, in document: MarkdownDocument, block: ClosedRange<Int>) -> ClosedRange<Int> {
        let indent = document.lines[index].indent
        var last = index
        var next = index + 1
        while next <= block.upperBound {
            let line = document.lines[next]
            if line.kind != .blank {
                guard line.isCode || line.indent > indent else { break }
                last = next
            }
            next += 1
        }
        return index...last
    }

    private static func shiftCode(
        in document: MarkdownDocument, selection: Range<Int>, lines: ClosedRange<Int>, deeper: Bool
    ) -> TextEdit? {
        let units = document.units
        var session = EditSession(document, selection: selection)
        if deeper, lines.count == 1 {
            session.apply([.init(selection, "    ")])
            let caret = selection.lowerBound + 4
            session.selection = caret..<caret
            return session.finish()
        }
        var changes: [EditSession.Change] = []
        for index in lines where document.lines[index].kind == .code {
            let line = document.lines[index]
            let start = line.start + line.quoteEnd
            if deeper {
                if start < line.textEnd { changes.append(.init(start..<start, "    ")) }
            } else {
                let blanks = units[start..<line.textEnd].prefix(4).prefix(while: \.isBlank)
                let count = blanks.first == Unit.tab ? 1 : blanks.count
                if count > 0 { changes.append(.init(start..<start + count, [])) }
            }
        }
        guard !changes.isEmpty else { return nil }
        session.apply(changes)
        return session.finish()
    }

    // MARK: - Tasks

    static func toggleTask(at index: Int, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let line = document.lines[index]
        guard let isDone = line.item?.isDone else { return nil }
        let mark = LineStyle.taskBox(of: line, in: document.units).lowerBound + 1
        return TextEdit(mark..<mark + 1, isDone ? " " : "x", selection: selection)
    }

    // MARK: - Numbers

    /// Puts the numbers around a line back in order, keeping the number each list starts with.
    /// - Parameters:
    ///   - restarting: items that have just moved; one that begins a list counts from 1.
    ///   - growth: how much wider the markers of some items have just become.
    static func renumber(
        _ session: inout EditSession, around index: Int, restarting: Set<Int> = [], growth widened: [Int: Int] = [:]
    ) {
        struct Level {
            var indent: Int
            var number: Int?
            /// How much wider the number became. What is nested has to follow.
            var growth = 0
        }
        let document = session.document
        guard document.lines.indices.contains(index) else { return }
        let block = listBlock(around: index, in: document)
        guard !widened.isEmpty || document.lines[block].contains(where: { $0.item?.number != nil }) else { return }

        let units = document.units
        var levels: [Level] = []
        var changes: [EditSession.Change] = []
        for index in block {
            let line = document.lines[index]
            let start = line.start + line.quoteEnd
            let indent = units.skippingBlanks(from: start, limit: line.textEnd) - start
            guard line.kind != .blank else { continue }
            if line.item != nil { levels.removeAll { $0.indent > indent } }
            let offset = levels.filter { $0.indent < indent }.reduce(0) { $0 + $1.growth }
            if offset > 0 { changes.append(.init(start..<start, [UInt16](repeating: Unit.space, count: offset))) }
            if offset < 0 { changes.append(.init(start..<start + min(-offset, indent), [])) }

            guard let item = line.item else { continue }
            guard let number = item.number else {
                levels.removeAll { $0.indent == indent }
                levels.append(Level(indent: indent, growth: widened[index] ?? 0))
                continue
            }
            var expected = restarting.contains(index) ? 1 : number
            if let sibling = levels.last, sibling.indent == indent, let previous = sibling.number { expected = previous + 1 }
            levels.removeAll { $0.indent == indent }
            let end = numberEnd(of: line, in: units)
            let digits = line.start + line.markerStart..<end
            let new = Array("\(expected)")
            if expected != number { changes.append(.init(digits, new)) }
            let growth = (expected == number ? 0 : new.count - digits.count) + (widened[index] ?? 0)
            levels.append(Level(indent: indent, number: expected, growth: growth))
        }
        session.apply(changes)
    }

    /// The lines of the list around an item. One blank line does not end it.
    static func listBlock(around index: Int, in document: MarkdownDocument) -> ClosedRange<Int> {
        let lines = document.lines
        let depth = lines[index].quoteDepth

        /// The far edge of what belongs to the list next to a line, or `nil` when the list ends there.
        func edge(from index: Int, by step: Int) -> Int? {
            var candidate = index + step
            if lines.indices.contains(candidate), lines[candidate].kind == .blank { candidate += step }
            guard lines.indices.contains(candidate), lines[candidate].quoteDepth == depth else { return nil }
            if let code = document.codeBlock(around: candidate) {
                guard lines[code.lowerBound].indent >= 2 else { return nil }
                return step > 0 ? code.upperBound : code.lowerBound
            }
            return lines[candidate].item != nil || (lines[candidate].kind != .blank && lines[candidate].indent >= 2) ? candidate : nil
        }

        var first = index
        while let next = edge(from: first, by: -1) { first = next }
        var last = index
        while let next = edge(from: last, by: 1) { last = next }
        return first...last
    }

    /// Position of the `.` or `)` after the number.
    static func numberEnd(of line: MarkdownLine, in units: [UInt16]) -> Int {
        var end = line.start + line.markerStart
        while end < line.textEnd, units[end].isDigit { end += 1 }
        return end
    }

    // MARK: - Quotes

    /// The `>` markers of a line, always with a space at the end.
    static func quotePrefix(of line: MarkdownLine, in units: [UInt16]) -> [UInt16] {
        guard line.quoteDepth > 0 else { return [] }
        let prefix = Array(units[line.start..<line.start + line.quoteEnd])
        return prefix.last?.isBlank == true ? prefix : prefix + [Unit.space]
    }

    private static func lastQuoteMarker(of line: MarkdownLine, in units: [UInt16]) -> Range<Int> {
        let end = line.start + line.quoteEnd
        let outer = LineScanner.quotePrefix(in: units, from: line.start, limit: end, maximumDepth: line.quoteDepth - 1)
        return outer.end..<end
    }
}

nonisolated extension MarkdownDocument {
    /// The kind of line break the text uses.
    var lineBreak: [UInt16] {
        lines[0].breakLength == 2 ? [Unit.carriageReturn, Unit.newline] : [Unit.newline]
    }
}
