import Foundation

/// How a result enters the note.
nonisolated enum NoteAIPlacement: Hashable, Sendable {
    /// In the place of the text it was made from.
    case replace
    /// After it, without touching it.
    case insert
}

/// One change of the text, small enough to be undone in one step.
nonisolated enum NoteAIEdit: Equatable, Sendable {
    case selection(String)
    case everything(String)
}

/// A finished answer and the text it was made from.
nonisolated struct NoteAIResult: Equatable, Sendable {
    var action: NoteAIAction
    var output: String
    /// The note when the request was made.
    var note: String
    /// The selection when the request was made. `nil` for the whole note.
    var selection: String?
    /// The person stopped it halfway.
    var isPartial = false

    /// Takes off the code fence some models put around everything.
    static func cleaned(_ output: String, original: String) -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```"), trimmed.hasSuffix("\n```"),
              let fence = trimmed.prefixMatch(of: /```(?:markdown|md)?[ \t]*\n/)
        else { return trimmed }
        let inside = trimmed[fence.range.upperBound...].dropLast(4)
        // Another fence inside means that the outer ones may belong to two different blocks.
        return inside.contains("```") && fence.output == "```\n" ? trimmed : String(inside)
    }

    /// Whether the original text is still there to be replaced. Something typed after the request is never lost.
    func canReplace(in text: String, selected: String) -> Bool {
        guard !isPartial, action != .proceed else { return false }
        guard let selection else { return text == note }
        return selected == selection || Self.onlyRange(of: selection, in: text) != nil
    }

    /// Where it goes by itself.
    func suggestedPlacement(in text: String, selected: String) -> NoteAIPlacement {
        let replaces = action.rewrites || (isCustom && selection != nil)
        return replaces && canReplace(in: text, selected: selected) ? .replace : .insert
    }

    /// A rewrite that lost a good part of the text deserves a second look before it takes its place.
    var isSuspiciouslyShort: Bool {
        guard action.rewrites, action != .shorten, !isPartial else { return false }
        let original = (selection ?? note).count
        return original > 400 && output.count * 2 < original
    }

    private var isCustom: Bool { if case .custom = action { true } else { false } }

    /// - Parameters:
    ///   - text: the note now, which may have changed since.
    ///   - selected: the selection now.
    func edit(_ placement: NoteAIPlacement, in text: String, selected: String) -> NoteAIEdit {
        switch placement {
        case .replace where canReplace(in: text, selected: selected):
            guard let selection else { return .everything(output) }
            // Spaces and line breaks around the selection stay as they were.
            let replacement = String(selection.prefix(while: \.isWhitespace)) + output + Self.trailingSpace(of: selection)
            if selected == selection { return .selection(replacement) }
            guard let range = Self.onlyRange(of: selection, in: text) else { return .everything(Self.joined(text, output)) }
            return .everything(text.replacingCharacters(in: range, with: replacement))
        case .replace, .insert:
            if let selection {
                let addition = Self.joined(selection, output, continues: action == .proceed) + Self.trailingSpace(of: selection)
                if selected == selection { return .selection(addition) }
                if let range = Self.onlyRange(of: selection, in: text) {
                    return .everything(text.replacingCharacters(in: range, with: addition))
                }
            }
            return .everything(Self.joined(text, output, continues: action == .proceed))
        }
    }

    /// Puts one text after the other with the space Markdown needs between them.
    /// - Parameter continues: the second goes on with the sentence or the list the first one stopped at.
    static func joined(_ first: String, _ second: String, continues: Bool = false) -> String {
        let base = String(first.dropLast(trailingSpace(of: first).count))
        guard !base.isEmpty else { return second }
        guard continues else { return base + "\n\n" + second }

        let endsParagraph = first.hasSuffix("\n\n")
        let lastLine = base.split(whereSeparator: \.isNewline).last ?? ""
        let item = /\s*(?:[-*+]|\d{1,4}[.)])\s/
        if second.prefixMatch(of: item) != nil {
            return base + (lastLine.prefixMatch(of: item) != nil ? "\n" : "\n\n") + second
        }
        let startsBlock = second.prefixMatch(of: /#{1,6}\s|>|```|\|/) != nil
        let isHeading = lastLine.prefixMatch(of: /\s*#{1,6}\s/) != nil
        guard !startsBlock, !isHeading, !endsParagraph else { return base + "\n\n" + second }
        if first.hasSuffix("\n") { return base + "\n" + second }
        // Models leave out the space the sentence needs to go on.
        return base + (second.first.map { ",.;:!?)".contains($0) } == true ? "" : " ") + second
    }

    private static func trailingSpace(of text: String) -> String {
        String(text.reversed().prefix(while: \.isWhitespace).reversed())
    }

    private static func onlyRange(of part: String, in text: String) -> Range<String.Index>? {
        guard !part.isEmpty, let first = text.range(of: part) else { return nil }
        let next = text.index(after: first.lowerBound)
        return text.range(of: part, range: next..<text.endIndex) == nil ? first : nil
    }
}
