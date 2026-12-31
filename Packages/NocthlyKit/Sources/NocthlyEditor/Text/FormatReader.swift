import Foundation

nonisolated extension EditorFormats {
    /// What the selection already is.
    init(_ document: MarkdownDocument, selection: Range<Int>) {
        self.init()
        let line = document.line(at: selection.lowerBound)
        heading = line.headingLevel
        isQuote = line.quoteDepth > 0
        isCodeBlock = line.isCode
        isBulletList = BlockFormatting.ListKind.bullet.matches(line.item)
        isNumberedList = BlockFormatting.ListKind.numbered.matches(line.item)
        isTaskList = BlockFormatting.ListKind.task.matches(line.item)
        guard !line.isCode else { return }
        // A selection over a whole long note is not worth reading on every step of the pointer.
        guard selection.count <= 20_000 else { return }
        isBold = InlineFormatting.isActive(.bold, in: document, selection: selection)
        isItalic = InlineFormatting.isActive(.italic, in: document, selection: selection)
        isStrikethrough = InlineFormatting.isActive(.strikethrough, in: document, selection: selection)
        isCode = InlineFormatting.isActive(.code, in: document, selection: selection)
    }
}
