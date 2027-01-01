import Foundation

/// Something of the person that a question points to with "@", e.g. a note or a connected service. Its name stays in the text, where
/// it was written, and what it is goes beside it.
public struct MessageReference: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case note, meeting, event, connection, project, skill }

    private static let longestName = 48

    public var kind: Kind
    /// What finds it again: the id of a note, a meeting, a connection or a project, and the name of a skill.
    public var target: String
    /// In one line, as it is in the text after the "@".
    public var name: String
    /// What tells it from others, e.g. when it was or whose account it is.
    public var detail: String
    /// The mark of the service, of a connection.
    public var serviceID: String?
    /// What is known of an event when it is chosen. Nothing finds one by its id later.
    public var facts: String?
    /// Where an event is, to be opened.
    public var url: URL?

    public var id: String { "\(kind.rawValue)/\(target)" }
    public var mention: String { "@" + name }

    public init(kind: Kind, target: String, name: String, detail: String = "", serviceID: String? = nil, facts: String? = nil, url: URL? = nil) {
        self.kind = kind
        self.target = target
        self.name = Self.short(name)
        self.detail = detail
        self.serviceID = serviceID
        self.facts = facts
        self.url = url
    }

    private static func short(_ name: String) -> String {
        let line = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > longestName ? line.prefix(longestName - 1).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}

/// Where the mentions are in a text.
public enum MentionText {
    public enum Piece: Hashable, Sendable {
        case text(String)
        case reference(MessageReference)
    }

    /// - Parameter mentions: with the "@".
    /// - Returns: in the order of the text, each with the place of its mention in `mentions`.
    public static func ranges(of mentions: [String], in text: String) -> [(index: Int, range: Range<String.Index>)] {
        // "@Plano de lançamento" is not "@Plano".
        let ordered = mentions.enumerated().filter { $0.element.count > 1 }.sorted { $0.element.count > $1.element.count }
        guard !ordered.isEmpty else { return [] }
        var found: [(index: Int, range: Range<String.Index>)] = [], place = text.startIndex
        while let at = text[place...].firstIndex(of: "@") {
            let begins = at == text.startIndex || !isWord(text[text.index(before: at)])
            let match = begins ? ordered.first { mention in
                guard text[at...].hasPrefix(mention.element) else { return false }
                let end = text.index(at, offsetBy: mention.element.count)
                return end == text.endIndex || !isWord(text[end])
            } : nil
            if let match {
                let end = text.index(at, offsetBy: match.element.count)
                found.append((match.offset, at..<end))
                place = end
            } else {
                place = text.index(after: at)
            }
        }
        return found
    }

    public static func pieces(of text: String, _ references: [MessageReference]) -> [Piece] {
        var pieces: [Piece] = [], place = text.startIndex
        for (index, range) in ranges(of: references.map(\.mention), in: text) {
            if place < range.lowerBound { pieces.append(.text(String(text[place..<range.lowerBound]))) }
            pieces.append(.reference(references[index]))
            place = range.upperBound
        }
        if place < text.endIndex { pieces.append(.text(String(text[place...]))) }
        return pieces
    }

    /// What is being written after an "@", up to the caret.
    /// - Returns: `nil` when nobody is looking for anything there.
    public static func query(in text: String, before caret: String.Index) -> Range<String.Index>? {
        guard let at = text[..<caret].lastIndex(of: "@"), at == text.startIndex || !isWord(text[text.index(before: at)]) else { return nil }
        let start = text.index(after: at), words = text[start..<caret]
        guard words.count <= 40, words.first?.isWhitespace != true, !words.contains(where: \.isNewline), !words.hasSuffix("  ") else { return nil }
        return start..<caret
    }

    /// An address has an "@" too.
    private static func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
}
