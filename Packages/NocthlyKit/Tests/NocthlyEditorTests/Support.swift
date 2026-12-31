import Foundation
import Testing
@testable import NocthlyEditor

/// A document with a selection, written as text: `^` is the caret and `‹…›` is a selection.
struct Marked: CustomStringConvertible, Equatable {
    var document: MarkdownDocument
    var selection: Range<Int>

    init(_ marked: String) {
        var units: [UInt16] = []
        var start: Int?
        var end: Int?
        for character in marked {
            switch character {
            case "^": (start, end) = (units.count, units.count)
            case "‹": start = units.count
            case "›": end = units.count
            default: units += Array(String(character).utf16)
            }
        }
        document = MarkdownDocument(units: units)
        selection = (start ?? units.count)..<(end ?? units.count)
    }

    init(document: MarkdownDocument, selection: Range<Int>) {
        self.document = document
        self.selection = selection
    }

    var description: String {
        let units = document.units
        let before = String(decoding: units[..<selection.lowerBound], as: UTF16.self)
        let after = String(decoding: units[selection.upperBound...], as: UTF16.self)
        guard !selection.isEmpty else { return before + "^" + after }
        return before + "‹" + String(decoding: units[selection], as: UTF16.self) + "›" + after
    }

    func applying(_ edit: TextEdit) -> Marked {
        var copy = document
        copy.replace(edit.range, with: edit.replacement)
        #expect(copy == MarkdownDocument(units: copy.units), "an edit must leave the same lines as reading everything again")
        return Marked(document: copy, selection: edit.selection)
    }
}

/// Runs an edit on marked text and gives the result back as marked text. `nil` when the edit does not apply.
func edited(_ marked: String, _ edit: (MarkdownDocument, Range<Int>) -> TextEdit?) -> String? {
    let start = Marked(marked)
    return edit(start.document, start.selection).map { start.applying($0).description }
}

/// Types a text one character at a time, as the editor does.
func typing(_ text: String, into marked: String) -> String {
    var state = Marked(marked)
    for character in text {
        let edit: TextEdit
        if character == "\n" {
            edit = ListEditing.newline(in: state.document, selection: state.selection)
                ?? BlockFormatting.insertInline("\n", in: state.document, selection: state.selection)
        } else {
            edit = TypingRules.insert(String(character), in: state.document, selection: state.selection)
                ?? BlockFormatting.insertInline(String(character), in: state.document, selection: state.selection)
        }
        state = state.applying(edit)
    }
    return state.description
}

/// The same numbers on every run, so that a failure can be repeated.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

extension MarkdownDocument {
    var kinds: [MarkdownLine.Kind] { lines.map(\.kind) }
}
