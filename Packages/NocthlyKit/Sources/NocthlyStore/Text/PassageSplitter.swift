import Foundation

/// Cuts a text in stretches that make sense on their own: under one heading, whole paragraphs, never too long to read many of them.
enum PassageSplitter {
    struct Passage: Hashable, Sendable {
        /// The heading it is under.
        var heading: String?
        var text: String
    }

    /// A stretch this long ends with its paragraph.
    static let comfortableLength = 900
    /// A paragraph longer than this is cut, at the end of a sentence if there is one.
    static let maximumLength = 1_400

    static func passages(of text: String) -> [Passage] {
        var passages: [Passage] = [], heading: String?, stretch = "", paragraph = "", isCode = false

        func endStretch() {
            if !stretch.isEmpty { passages.append(Passage(heading: heading, text: stretch)) }
            stretch = ""
        }
        func endParagraph() {
            let whole = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            paragraph = ""
            for piece in pieces(of: whole) {
                if !stretch.isEmpty, stretch.count + piece.count > maximumLength { endStretch() }
                stretch += (stretch.isEmpty ? "" : "\n\n") + piece
                if stretch.count >= comfortableLength { endStretch() }
            }
        }
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let start = line.drop(while: \.isWhitespace)
            if start.hasPrefix("```") || start.hasPrefix("~~~") { isCode.toggle() }
            if !isCode, let title = title(in: start) {
                endParagraph()
                endStretch()
                heading = title
            } else if start.isEmpty, !isCode {
                endParagraph()
            } else {
                paragraph += line + "\n"
            }
        }
        endParagraph()
        endStretch()
        return passages
    }

    private static func title(in line: Substring) -> String? {
        let text = line.drop { $0 == "#" }, level = line.count - text.count
        guard (1...6).contains(level), text.first?.isWhitespace == true else { return nil }
        let title = text.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces))
        return title.isEmpty ? nil : title
    }

    private static func pieces(of paragraph: String) -> [Substring] {
        var rest = Substring(paragraph), pieces: [Substring] = []
        while let limit = rest.index(rest.startIndex, offsetBy: maximumLength, limitedBy: rest.endIndex), limit < rest.endIndex {
            let room = rest[..<limit], half = rest.index(rest.startIndex, offsetBy: maximumLength / 2)
            let sentence = room.indices.dropFirst(maximumLength / 2).last { index in
                ".?!\n…".contains(room[index]) && rest[rest.index(after: index)].isWhitespace
            }
            let cut = sentence.map { rest.index(after: $0) } ?? room[half...].lastIndex(where: \.isWhitespace) ?? limit
            pieces.append(rest[..<cut])
            rest = rest[cut...].drop(while: \.isWhitespace)
        }
        if !rest.isEmpty { pieces.append(rest) }
        return pieces
    }
}
