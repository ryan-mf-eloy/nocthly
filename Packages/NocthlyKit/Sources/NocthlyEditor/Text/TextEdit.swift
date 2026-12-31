import Foundation

/// A change to the text and where the selection goes. It is one step of undo.
nonisolated struct TextEdit: Hashable, Sendable {
    var range: Range<Int>
    var replacement: [UInt16]
    var selection: Range<Int>

    init(_ range: Range<Int>, _ replacement: [UInt16], selection: Range<Int>) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }

    init(_ range: Range<Int>, _ replacement: String, selection: Range<Int>) {
        self.init(range, Array(replacement), selection: selection)
    }

    /// Only moves the caret.
    static func move(to position: Int) -> TextEdit { TextEdit(position..<position, [], selection: position..<position) }

    var changesText: Bool { !range.isEmpty || !replacement.isEmpty }

    /// The smallest change that turns one text into another.
    static func difference(from old: [UInt16], to new: [UInt16], selection: Range<Int>) -> TextEdit {
        let shortest = min(old.count, new.count)
        var prefix = 0
        while prefix < shortest, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < shortest - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        // Never cut an emoji or a CRLF in half.
        if prefix > 0, prefix < old.count || prefix < new.count, UTF16.isLeadSurrogate(old[prefix - 1]) || old[prefix - 1] == Unit.carriageReturn {
            prefix -= 1
        }
        if suffix > 0, UTF16.isTrailSurrogate(old[old.count - suffix]) || old[old.count - suffix] == Unit.newline {
            suffix -= 1
        }
        return TextEdit(prefix..<old.count - suffix, Array(new[prefix..<new.count - suffix]), selection: selection)
    }
}

/// Applies several small changes, one after the other, and gives back a single edit.
nonisolated struct EditSession {
    struct Change: Hashable {
        var range: Range<Int>
        var replacement: [UInt16]

        init(_ range: Range<Int>, _ replacement: [UInt16]) {
            self.range = range
            self.replacement = replacement
        }

        init(_ range: Range<Int>, _ replacement: String) { self.init(range, Array(replacement)) }
    }

    private let original: [UInt16]
    private(set) var document: MarkdownDocument
    var selection: Range<Int>

    init(_ document: MarkdownDocument, selection: Range<Int>) {
        original = document.units
        self.document = document
        self.selection = selection
    }

    /// Makes changes that do not overlap, all of them written against the text as it is now. The selection follows.
    mutating func apply(_ changes: [Change]) {
        let isCaret = selection.isEmpty
        let lower = Self.map(selection.lowerBound, through: changes, staysBefore: false)
        let upper = isCaret ? lower : Self.map(selection.upperBound, through: changes, staysBefore: true)
        // From the end, so that no change moves another. Of two at the same place, the later one goes in first.
        let order = changes.enumerated().sorted {
            ($0.element.range.lowerBound, $0.element.range.upperBound, $0.offset) > ($1.element.range.lowerBound, $1.element.range.upperBound, $1.offset)
        }
        for (_, change) in order { document.replace(change.range, with: change.replacement) }
        selection = lower..<max(lower, upper)
    }

    /// Where a position ends up.
    /// - Parameter staysBefore: what happens to a position right where text is inserted.
    static func map(_ position: Int, through changes: [Change], staysBefore: Bool) -> Int {
        var result = position
        for change in changes {
            if change.range.upperBound < position || (change.range.upperBound == position && !(staysBefore && change.range.isEmpty)) {
                result += change.replacement.count - change.range.count
            } else if change.range.lowerBound < position {
                // Inside what was replaced: keep the distance from its start as far as it goes.
                result += min(position - change.range.lowerBound, change.replacement.count) - (position - change.range.lowerBound)
            }
        }
        return result
    }

    func finish() -> TextEdit { .difference(from: original, to: document.units, selection: selection) }
}
