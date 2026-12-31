import Foundation

/// One line of Markdown as a person reads it, for titles and excerpts.
nonisolated enum PlainLine {
    /// Longest part of a line worth reading: the list never shows more.
    static let limit = 400

    /// `nil` for lines with nothing to show: blank ones, dividers and code fences.
    static func text(of line: some StringProtocol) -> String? {
        let trimmed = line.prefix(limit).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !isRule(trimmed), !trimmed.hasPrefix("```"), !trimmed.hasPrefix("~~~") else { return nil }
        let plain = withoutMarks(withoutBlockMarker(trimmed)).trimmingCharacters(in: .whitespaces)
        return plain.isEmpty ? nil : plain
    }

    /// The first line of a text with something to read.
    static func first(of text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            if let plain = self.text(of: line) { return plain }
        }
        return nil
    }

    /// The last one, looked for from the end: it is read again with every piece of a text being written.
    static func last(of text: String) -> String? {
        for line in text.suffix(limit).split(whereSeparator: \.isNewline).reversed() {
            if let plain = self.text(of: line) { return plain }
        }
        return nil
    }

    /// "---", "***" or the separator row of a table.
    private static func isRule(_ line: String) -> Bool {
        line.count >= 3 && line.allSatisfy { "-*_=|: ".contains($0) }
    }

    static func withoutBlockMarker(_ line: String) -> String {
        var rest = Substring(line)
        while rest.first == ">" { rest = rest.dropFirst().drop(while: \.isWhitespace) }
        let hashes = rest.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), rest.dropFirst(hashes).first?.isWhitespace ?? true { return String(rest.dropFirst(hashes)) }
        if let list = rest.prefixMatch(of: /(?:[-*+]|\d{1,4}[.)])\s+(?:\[[ xX]\]\s*)?/) { return String(rest[list.range.upperBound...]) }
        if rest.first == "|" { return String(rest.replacing("|", with: " ")) }
        return String(rest)
    }

    /// Drops emphasis, code and link syntax and keeps the words.
    static func withoutMarks(_ line: String) -> String {
        guard line.contains(where: { "*_~`[\\".contains($0) }) else { return line }
        var output = ""
        var rest = Substring(line)
        while let character = rest.first {
            switch character {
            case "\\":
                rest = rest.dropFirst()
                output.append(rest.first ?? character)
                rest = rest.dropFirst()
            case "`":
                rest = rest.dropFirst()
            case "*", "_", "~":
                let run = rest.prefix { $0 == character }
                rest = rest.dropFirst(run.count)
                let before = output.last, after = rest.first
                // "snake_case" and "2 * 3" are not emphasis.
                let isInWord = before?.isWordPart == true && after?.isWordPart == true
                let isAlone = before?.isWhitespace != false && after?.isWhitespace != false
                if isInWord || isAlone { output += run }
            case "!" where rest.dropFirst().first == "[":
                rest = rest.dropFirst()
            case "[":
                if let link = rest.prefixMatch(of: /\[\[([^\[\]]+)\]\]/) {
                    output += NoteLink(link.1).label
                    rest = rest[link.range.upperBound...]
                } else if let link = rest.prefixMatch(of: /\[([^\[\]]*)\]\([^()]*(?:\([^()]*\)[^()]*)*\)/) {
                    output += link.1
                    rest = rest[link.range.upperBound...]
                } else {
                    output.append(character)
                    rest = rest.dropFirst()
                }
            default:
                output.append(character)
                rest = rest.dropFirst()
            }
        }
        return output
    }
}

nonisolated private extension Character {
    var isWordPart: Bool { isLetter || isNumber }
}

/// What the list shows of a note, read from its first lines only: notes can be very long.
nonisolated struct NoteHeadline: Hashable, Sendable {
    /// `nil` while nothing was written.
    var title: String?
    /// The first line below the title.
    var excerpt: String

    init(_ body: String) {
        var lines: [String] = []
        var rest = Substring(body)
        while lines.count < 2, !rest.isEmpty {
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            if let line = PlainLine.text(of: rest[..<end]) { lines.append(line) }
            rest = rest[end...].dropFirst()
        }
        title = lines.first
        excerpt = lines.count > 1 ? lines[1] : ""
    }
}

nonisolated enum WordCount {
    /// Runs of letters and digits between spaces, so Markdown marks on their own do not count.
    static func count(_ text: String) -> Int {
        var count = 0
        var isCounted = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                isCounted = false
            } else if !isCounted, scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                isCounted = true
                count += 1
            }
        }
        return count
    }

    /// Off the main actor, for text long enough to be felt while typing.
    static func countInBackground(_ text: String) async -> Int { count(text) }
}
