import Foundation

/// Pairs of `**`, backticks, brackets and quotes. `nil` means that the key does what it always does.
///
/// A pair is only added where a word could begin and nothing follows, and typing the closing character moves over
/// the one that is already there.
nonisolated enum TypingRules {
    static func insert(_ text: String, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let typed = Array(text)
        guard typed.count == 1, let unit = typed.first else { return nil }
        let line = document.line(at: selection.lowerBound)
        guard line.kind != .fenceOpen, line.kind != .fenceClose, selection.upperBound <= line.textEnd else { return nil }
        let context = Context(document: document, line: line, caret: selection.lowerBound)
        if !selection.isEmpty { return wrap(selection, in: unit, context) }

        if unit == Unit.space { return startTask(context) }
        if unit == Unit.backtick, let fence = openFence(context) { return fence }
        if context.before == Unit.backslash { return nil }
        if skips(over: unit, context) { return .move(to: context.caret + 1) }
        return pair(unit, context)
    }

    /// The same rules for a character that is already in the text, right before the caret. Accent keys write their
    /// quotes and backticks through the input method, which must not be interrupted.
    static func complete(_ text: String, in document: MarkdownDocument, caret: Int) -> TextEdit? {
        let start = caret - text.utf16.count
        guard start >= 0 else { return nil }
        var target = document
        target.replace(start..<caret, with: [])
        guard let edit = insert(text, in: target, selection: start..<start) else { return nil }
        target.replace(edit.range, with: edit.replacement)
        return .difference(from: document.units, to: target.units, selection: edit.selection)
    }

    /// Backspace between the two halves of an empty pair removes both.
    static func deleteBackward(in document: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        guard selection.isEmpty else { return nil }
        let line = document.line(at: selection.lowerBound)
        let context = Context(document: document, line: line, caret: selection.lowerBound)
        guard let before = context.before, let after = context.after, closing(of: before) == after else { return nil }
        if before == after, before == Unit.asterisk || before == Unit.tilde || before == Unit.backtick {
            let units = document.units
            let left = units.runLength(of: before, before: context.caret, limit: line.start)
            let right = units.runLength(of: before, at: context.caret, limit: line.textEnd)
            guard left == right else { return nil }
        }
        return TextEdit(context.caret - 1..<context.caret + 1, [], selection: context.caret - 1..<context.caret - 1)
    }

    private struct Context {
        let document: MarkdownDocument
        let line: MarkdownLine
        let caret: Int
        let isCode: Bool
        let layout: InlineLayout

        init(document: MarkdownDocument, line: MarkdownLine, caret: Int) {
            self.document = document
            self.line = line
            self.caret = caret
            layout = line.isCode ? InlineLayout() : InlineScanner.scan(document.units, line.content)
            isCode = line.isCode || layout.spans.contains {
                $0.format == .code && $0.outer.lowerBound < caret && caret < $0.outer.upperBound
            }
        }

        var units: [UInt16] { document.units }
        var before: UInt16? { caret > line.start ? units[caret - 1] : nil }
        var after: UInt16? { caret < line.textEnd ? units[caret] : nil }

        func count(of unit: UInt16) -> Int { units[line.start..<caret].count { $0 == unit } }

        /// Nothing that a new pair would push away.
        var isFollowedByNothing: Bool {
            guard let after else { return true }
            return after.isWhitespace || Self.closers.contains(after)
        }

        private static let closers = Set(Array(")]}\"'*_~`.,;:!?|"))
    }

    private static func closing(of unit: UInt16) -> UInt16? {
        switch unit {
        case Unit.openParenthesis: Unit.closeParenthesis
        case Unit.openBracket: Unit.closeBracket
        case Unit.openBrace: Unit.closeBrace
        case Unit.doubleQuote, Unit.singleQuote, Unit.backtick, Unit.asterisk, Unit.tilde, Unit.underscore: unit
        default: nil
        }
    }

    // MARK: - Pairs

    private static func pair(_ unit: UInt16, _ context: Context) -> TextEdit? {
        guard context.isFollowedByNothing else { return nil }
        let before = context.before
        let startsWord = before.map { !$0.isWord && $0 != unit } ?? true
        switch unit {
        case Unit.openParenthesis, Unit.openBracket:
            break
        case Unit.openBrace, Unit.singleQuote:
            // An apostrophe is far more common than a quote in prose.
            guard context.isCode, unit == Unit.openBrace || startsWord else { return nil }
        case Unit.doubleQuote:
            guard startsWord, context.count(of: unit).isMultiple(of: 2) else { return nil }
        case Unit.backtick:
            guard startsWord, !context.isCode || context.line.isCode else { return nil }
        case Unit.asterisk, Unit.tilde:
            return emphasisPair(unit, context)
        default:
            return nil
        }
        guard let closing = closing(of: unit) else { return nil }
        let inside = context.caret + 1
        return TextEdit(context.caret..<context.caret, [unit, closing], selection: inside..<inside)
    }

    /// One asterisk may be a bullet or a product, so only the second one makes a pair.
    private static func emphasisPair(_ unit: UInt16, _ context: Context) -> TextEdit? {
        guard !context.isCode else { return nil }
        let units = context.units
        let caret = context.caret
        let left = units.runLength(of: unit, before: caret, limit: context.line.start)
        let right = units.runLength(of: unit, at: caret, limit: context.line.textEnd)
        let inside = caret + 1
        // `**|**` becomes `***|***`.
        if left == 2, right == 2, unit == Unit.asterisk { return TextEdit(caret..<caret, [unit, unit], selection: inside..<inside) }
        guard left == 1, right == 0 else { return nil }
        if caret - 2 >= context.line.start, !units[caret - 2].isWhitespace, units[caret - 2].isWord { return nil }
        return TextEdit(caret..<caret, [unit, unit, unit], selection: inside..<inside)
    }

    private static func skips(over unit: UInt16, _ context: Context) -> Bool {
        guard context.after == unit else { return false }
        switch unit {
        case Unit.closeParenthesis: return context.count(of: Unit.openParenthesis) > context.count(of: unit)
        case Unit.closeBracket: return context.count(of: Unit.openBracket) > context.count(of: unit)
        case Unit.closeBrace: return context.isCode && context.count(of: Unit.openBrace) > context.count(of: unit)
        case Unit.doubleQuote, Unit.backtick: return !context.count(of: unit).isMultiple(of: 2)
        case Unit.singleQuote: return context.isCode && !context.count(of: unit).isMultiple(of: 2)
        case Unit.asterisk, Unit.tilde:
            return context.layout.spans.contains { $0.content.upperBound <= context.caret && context.caret < $0.outer.upperBound }
        default: return false
        }
    }

    private static func wrap(_ selection: Range<Int>, in unit: UInt16, _ context: Context) -> TextEdit? {
        let isEmphasis = unit == Unit.asterisk || unit == Unit.underscore || unit == Unit.tilde || unit == Unit.backtick
        if context.line.isCode, isEmphasis { return nil }
        if unit == Unit.openBrace, !context.isCode { return nil }
        guard let closing = closing(of: unit) else { return nil }
        let text = Array(context.units[selection])
        guard text.contains(where: { !$0.isWhitespace }) else { return nil }
        return TextEdit(selection, [unit] + text + [closing], selection: selection.lowerBound + 1..<selection.upperBound + 1)
    }

    // MARK: - Shorthands

    /// `[] ` at the start of a line or of an item makes a task.
    private static func startTask(_ context: Context) -> TextEdit? {
        guard !context.isCode, context.before == Unit.closeBracket else { return nil }
        let line = context.line
        let isItem = line.item != nil
        let start = line.start + (isItem ? line.contentStart : line.markerStart)
        guard line.item?.isDone == nil, start + 2 == context.caret, context.units[start] == Unit.openBracket else { return nil }
        let marker = isItem ? "[ ] " : "- [ ] "
        let caret = start + marker.utf16.count
        return TextEdit(start..<context.caret, marker, selection: caret..<caret)
    }

    /// The third backtick of a line brings the closing fence, so that the rest of the note does not become code.
    private static func openFence(_ context: Context) -> TextEdit? {
        let line = context.line
        let start = line.start + line.markerStart
        guard !line.isCode, line.item == nil, start + 2 == context.caret, context.caret == line.textEnd,
              context.units[start] == Unit.backtick, context.units[start + 1] == Unit.backtick else { return nil }
        let indent = Array(context.units[line.start + line.quoteEnd..<start])
        let closing = context.document.lineBreak + ListEditing.quotePrefix(of: line, in: context.units) + indent + Array("```")
        let caret = context.caret + 1
        return TextEdit(context.caret..<context.caret, [Unit.backtick] + closing, selection: caret..<caret)
    }
}
