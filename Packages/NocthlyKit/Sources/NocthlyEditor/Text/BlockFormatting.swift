import Foundation

/// What a whole line is: heading, list, quote, code. Also the blocks that are inserted ready-made.
nonisolated enum BlockFormatting {
    enum ListKind: Hashable, Sendable {
        case bullet, numbered, task

        func matches(_ item: MarkdownLine.ListItem?) -> Bool {
            guard let item else { return false }
            return switch self {
            case .bullet: item.number == nil && item.isDone == nil
            case .numbered: item.number != nil && item.isDone == nil
            case .task: item.isDone != nil
            }
        }

        /// - Parameter isTask: with the `[ ]`, which children are not indented by.
        func marker(isTask: Bool = true) -> String {
            switch self {
            case .bullet: "- "
            case .numbered: "1. "
            case .task: isTask ? "- [ ] " : "- "
            }
        }
    }

    /// The lines a block command acts on: the ones with text or, when there are none, the one with the caret.
    private static func targets(in document: MarkdownDocument, selection: Range<Int>) -> [Int] {
        let lines = document.lineIndices(in: selection).filter { !document.lines[$0].isCode && !document.lines[$0].isTable }
        let written = lines.filter { document.lines[$0].kind != .blank }
        return written.isEmpty ? Array(lines.prefix(1)) : written
    }

    // MARK: - Headings and lists

    /// - Parameter level: 0 for plain text.
    static func setHeading(_ level: Int, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let targets = targets(in: document, selection: selection)
        guard !targets.isEmpty else { return nil }
        let isActive = targets.allSatisfy { document.lines[$0].headingLevel == level }
        let marker = level == 0 || isActive ? "" : String(repeating: "#", count: min(level, 6)) + " "
        var session = EditSession(document, selection: selection)
        session.apply(targets.map { index in
            let line = document.lines[index]
            let start = line.start + (level == 0 ? 0 : line.quoteEnd)
            return .init(start..<line.start + line.contentStart, marker)
        })
        return session.finish()
    }

    static func toggleList(_ kind: ListKind, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let targets = targets(in: document, selection: selection)
        guard let first = targets.first else { return nil }
        let isActive = targets.allSatisfy { kind.matches(document.lines[$0].item) }
        var session = EditSession(document, selection: selection)
        session.apply(targets.compactMap { index in
            let line = document.lines[index]
            let content = line.start + line.contentStart
            if isActive { return .init(line.start + line.quoteEnd..<content, []) }
            guard !kind.matches(line.item) else { return nil }
            return .init(line.start + line.markerStart..<content, kind.marker())
        })
        // Children are indented as much as the marker of their parent is wide.
        let width = kind.marker(isTask: false).utf16.count
        let growth = isActive ? [:] : targets.reduce(into: [Int: Int]()) { result, index in
            guard let item = document.lines[index].item, !kind.matches(item) else { return }
            let line = document.lines[index]
            let old = item.isDone == nil ? line.contentStart - line.markerStart : LineStyle.taskBox(of: line, in: document.units).lowerBound - line.start - line.markerStart
            if old != width { result[index] = width - old }
        }
        ListEditing.renumber(&session, around: first, restarting: isActive ? [] : [first], growth: growth)
        return session.finish()
    }

    static func toggleQuote(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let lines = document.lineIndices(in: selection)
        let written = lines.filter { document.lines[$0].kind != .blank || document.lines[$0].quoteDepth > 0 }
        let isActive = !written.isEmpty && written.allSatisfy { document.lines[$0].quoteDepth > 0 }
        var session = EditSession(document, selection: selection)
        session.apply(lines.compactMap { index in
            let line = document.lines[index]
            guard isActive else { return .init(line.start..<line.start, "> ") }
            guard line.quoteDepth > 0 else { return nil }
            let end = LineScanner.quotePrefix(in: document.units, from: line.start, limit: line.textEnd, maximumDepth: 1).end
            return .init(line.start..<end, [])
        })
        return session.finish()
    }

    // MARK: - Code

    static func toggleCodeBlock(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let lines = document.lineIndices(in: selection)
        var session = EditSession(document, selection: selection)
        if let block = document.codeBlock(around: lines.lowerBound) {
            var changes = [EditSession.Change(document.lines[block.lowerBound].start..<document.lines[block.lowerBound].end, [])]
            let last = document.lines[block.upperBound]
            if block.count > 1, last.kind == .fenceClose {
                // Without a line below, the break to remove is the one above.
                let start = last.breakLength == 0 ? document.lines[block.upperBound - 1].textEnd : last.start
                changes.append(.init(max(start, changes[0].range.upperBound)..<last.end, []))
            }
            session.apply(changes)
            return session.finish()
        }
        let first = document.lines[lines.lowerBound]
        let last = document.lines[lines.upperBound]
        let quote = ListEditing.quotePrefix(of: first, in: document.units)
        let opening = quote + Array("```") + document.lineBreak
        session.apply([
            .init(first.start..<first.start, opening),
            .init(last.textEnd..<last.textEnd, document.lineBreak + quote + Array("```")),
        ])
        if selection.isEmpty {
            // At the end of the line the caret would have moved past the closing fence.
            let caret = selection.lowerBound + opening.count
            session.selection = caret..<caret
        }
        return session.finish()
    }

    // MARK: - Inserting

    static func insertDivider(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        insertBlock("---", in: document, at: selection.upperBound, selecting: nil)
    }

    static func insertTable(columns: [String], in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let table = TableEditing.markdown(rows: [columns, columns.map { _ in "" }])
        return insertBlock(table, in: document, at: selection.upperBound, selecting: 2..<2 + (columns.first ?? "").utf16.count)
    }

    /// Puts a block on lines of its own. An empty line is replaced; otherwise it goes below the current one.
    /// - Parameter selecting: part of the block to select. Without it the caret goes to the line after the block.
    static func insertBlock(
        _ text: String, in document: MarkdownDocument, at position: Int, selecting: Range<Int>?
    ) -> TextEdit? {
        var index = document.lineIndex(at: position)
        if let code = document.codeBlock(around: index) { index = code.upperBound }
        if let table = document.table(around: index) { index = table.upperBound }
        let line = document.lines[index]
        let isBlank = line.kind == .blank && line.quoteDepth == 0
        let lineBreak = document.lineBreak
        let previous = index > 0 ? document.lines[index - 1] : nil

        var new: [UInt16] = []
        // Right under a paragraph, `---` would turn it into a heading.
        if !isBlank { new += lineBreak + lineBreak } else if let previous, previous.kind != .blank { new += lineBreak }
        let blockStart = new.count
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { Array(String($0)) }
        new += Array(lines.joined(separator: lineBreak))
        let range = isBlank ? line.start..<line.textEnd : line.textEnd..<line.textEnd
        if let selecting {
            let start = range.lowerBound + blockStart
            return TextEdit(range, new, selection: start + selecting.lowerBound..<start + selecting.upperBound)
        }
        let isLast = index == document.lines.count - 1
        if isLast { new += lineBreak }
        let caret = range.lowerBound + new.count + (isLast ? 0 : line.breakLength)
        return TextEdit(range, new, selection: caret..<caret)
    }

    // MARK: - Links

    static func link(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let units = document.units
        let line = document.line(at: selection.lowerBound)
        guard !line.isCode, selection.upperBound <= line.textEnd else { return nil }
        // On a link that exists, go to its address.
        if let link = InlineScanner.scan(units, line.content).links.first(where: { $0.outer.contains(selection) && !$0.isBare }),
           case .web(let address) = link.target {
            return TextEdit(address.lowerBound..<address.lowerBound, [], selection: address)
        }
        let text = units.trimmingBlanks(selection)
        let selected = units.string(text)
        if PasteRules.isAddress(selected) {
            let caret = text.lowerBound + 1
            return TextEdit(text, "[](\(selected))", selection: caret..<caret)
        }
        // Without words yet, those come first.
        let caret = text.isEmpty ? selection.lowerBound + 1 : text.upperBound + 3
        return TextEdit(text.isEmpty ? selection : text, "[\(selected)]()", selection: caret..<caret)
    }

    static func insertInline(_ text: String, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit {
        let caret = selection.lowerBound + text.utf16.count
        return TextEdit(selection, text, selection: caret..<caret)
    }

    /// An image on a line of its own, so that it is not squeezed into a sentence.
    static func insertImage(path: String, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit {
        let address = path.contains(where: { $0 == " " || $0 == "(" || $0 == ")" }) ? "<\(path)>" : path
        let line = document.line(at: selection.lowerBound)
        let units = document.units
        let before = !units.trimmingBlanks(line.start + min(line.contentStart, selection.lowerBound - line.start)..<selection.lowerBound).isEmpty
        let end = document.line(at: selection.upperBound)
        let after = !units.trimmingBlanks(selection.upperBound..<max(end.textEnd, selection.upperBound)).isEmpty
        let isLast = end.breakLength == 0
        let new = (before ? document.lineBreak : []) + Array("![](\(address))") + (after || isLast ? document.lineBreak : [])
        let caret = selection.lowerBound + new.count + (after || isLast ? 0 : end.breakLength)
        return TextEdit(selection, new, selection: caret..<caret)
    }
}
