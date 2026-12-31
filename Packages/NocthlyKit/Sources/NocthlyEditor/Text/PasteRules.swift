import Foundation

nonisolated enum PasteRules {
    /// Whether the text is one web or mail address and nothing else.
    static func isAddress(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf16.count <= 2_048, !text.contains(where: \.isWhitespace) else { return false }
        let lowercased = text.lowercased()
        guard let scheme = ["https://", "http://", "mailto:"].first(where: lowercased.hasPrefix), text.utf16.count > scheme.utf16.count else {
            return false
        }
        return URL(string: text) != nil
    }

    /// Whether the picture that came along with a text is what to insert. Browsers give a dragged picture with its
    /// address. When there is a styled text too, the picture is only a drawing of it, as spreadsheets give.
    static func isPictureFirst(text: String, hasStyledText: Bool) -> Bool { text.isEmpty || !hasStyledText && isAddress(text) }

    /// What a paste changes.
    /// - Parameter html: a richer version of the same text, when the other app gave one.
    static func edit(pasting text: String, html: String?, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit {
        let line = document.line(at: selection.lowerBound)
        let units = document.units
        if !selection.isEmpty, !line.isCode, selection.upperBound <= line.textEnd, isAddress(text) {
            let words = units.trimmingBlanks(selection)
            let isAddressOfLink = selection.lowerBound - 2 >= line.start
                && units[selection.lowerBound - 1] == Unit.openParenthesis && units[selection.lowerBound - 2] == Unit.closeBracket
            if !words.isEmpty, !isAddressOfLink, !isAddress(units.string(words)) {
                let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let link = "[\(units.string(words))](\(address))"
                let caret = words.lowerBound + link.utf16.count
                return TextEdit(words, link, selection: caret..<caret)
            }
        }
        var pasted = text
        if !line.isCode {
            if let html, let markdown = HTMLConverter.markdown(from: html) {
                pasted = markdown
            } else if let table = TableEditing.markdown(fromTabSeparated: text) {
                pasted = table
            }
        }
        return plainEdit(pasting: pasted, in: document, selection: selection)
    }

    static func plainEdit(pasting text: String, in document: MarkdownDocument, selection: Range<Int>) -> TextEdit {
        let line = document.line(at: selection.lowerBound)
        // Inside a quote or indented code every line needs the same prefix.
        let prefix = line.quoteDepth > 0 && selection.lowerBound >= line.start + line.quoteEnd ? ListEditing.quotePrefix(of: line, in: document.units) : []
        let lines = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n").replacing("\u{0}", with: "")
            .split(separator: "\n", omittingEmptySubsequences: false).map { Array(String($0)) }
        let new = Array(lines.joined(separator: document.lineBreak + prefix))
        let caret = selection.lowerBound + new.count
        return TextEdit(selection, new, selection: caret..<caret)
    }
}
