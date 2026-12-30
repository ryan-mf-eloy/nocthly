import Foundation

/// A note without its Markdown markup: what search indexes, snippets show and mirror files are named after.
///
/// Works on UTF-8 bytes. Every marker is ASCII, and notes can be large.
struct PlainText {
    /// First line with visible text.
    private(set) var title = ""
    /// Every following line, joined by spaces.
    private(set) var text = ""
    /// Link and image destinations, as written.
    private(set) var links: [String] = []

    init(markdown: String) {
        var lines: [[UInt8]] = []
        var isCode = false
        for line in Array(markdown.utf8).split(whereSeparator: { $0 == .newline || $0 == .carriageReturn }) {
            let line = Self.trimmed(line)
            if line.starts(with: "```".utf8) || line.starts(with: "~~~".utf8) {
                isCode.toggle()
                continue
            }
            var output: [UInt8] = []
            if isCode {
                output.append(contentsOf: line)
            } else if !Self.isRule(line) {
                appendInline(Self.withoutBlockMarkers(line), to: &output)
            }
            let visible = Self.trimmed(output[...])
            if !visible.isEmpty { lines.append(Array(visible)) }
        }
        title = lines.first.map { String(decoding: $0, as: UTF8.self) } ?? ""
        text = String(decoding: Array(lines.dropFirst().joined(separator: [.space])), as: UTF8.self)
    }

    // MARK: Blocks

    /// "---", "***" or the separator row of a table.
    private static func isRule(_ line: ArraySlice<UInt8>) -> Bool {
        line.count >= 3 && line.allSatisfy { "-*_=|: ".utf8.contains($0) }
    }

    private static func withoutBlockMarkers(_ line: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        var line = line
        while line.first == .init(ascii: ">") { line = trimmed(line.dropFirst()) }
        let hashes = line.prefix { $0 == .init(ascii: "#") }.count
        if (1...6).contains(hashes), line.count == hashes || line.dropFirst(hashes).first == .space {
            return trimmed(line.dropFirst(hashes))
        }
        for bullet in ["- ", "* ", "+ "] where line.starts(with: bullet.utf8) {
            line = trimmed(line.dropFirst(2))
            for box in ["[ ]", "[x]", "[X]"] where line.starts(with: box.utf8) { return trimmed(line.dropFirst(3)) }
            break
        }
        return line
    }

    // MARK: Inline

    private mutating func appendInline(_ line: ArraySlice<UInt8>, to output: inout [UInt8]) {
        var index = line.startIndex
        while index < line.endIndex {
            let byte = line[index]
            switch byte {
            case .init(ascii: "\\") where line[(index + 1)...].first?.isPunctuation == true:
                output.append(line[index + 1])
                index += 2
            case .init(ascii: "`"):
                index += 1
            case .init(ascii: "|") where line.first == byte:
                output.append(.space)
                index += 1
            case .init(ascii: "*"), .init(ascii: "_"), .init(ascii: "~"):
                let end = line[index...].firstIndex { $0 != byte } ?? line.endIndex
                let before = index > line.startIndex ? line[index - 1] : .space
                let after = end < line.endIndex ? line[end] : .space
                // "snake_case" and "2 * 3" are not emphasis.
                if (before.isWord && after.isWord) || (before.isSpace && after.isSpace) {
                    output.append(contentsOf: line[index..<end])
                }
                index = end
            case .init(ascii: "!") where line[(index + 1)...].first == .init(ascii: "["):
                index += 1
            case .init(ascii: "["):
                index = appendLink(in: line, at: index, to: &output)
            case .init(ascii: "<"):
                let content = line[(index + 1)...].prefix { $0 != .init(ascii: ">") }
                let isLink = content.contains(.init(ascii: ":")) && !content.contains(.space) && content.endIndex < line.endIndex
                if isLink {
                    output.append(contentsOf: content)
                    index = content.endIndex + 1
                } else {
                    output.append(byte)
                    index += 1
                }
            default:
                output.append(byte)
                index += 1
            }
        }
    }

    /// Handles `[label](destination "title")` and `[[Note|label]]`. Returns the index after what was consumed.
    private mutating func appendLink(in line: ArraySlice<UInt8>, at start: Int, to output: inout [UInt8]) -> Int {
        guard let close = Self.closing(.init(ascii: "["), .init(ascii: "]"), in: line, from: start) else {
            output.append(line[start])
            return start + 1
        }
        let label = line[(start + 1)..<close]
        if label.first == .init(ascii: "["), label.last == .init(ascii: "]") {
            let target = label.dropFirst().dropLast()
            appendInline(target.lastIndex(of: .init(ascii: "|")).map { target[($0 + 1)...] } ?? target, to: &output)
            return close + 1
        }
        let next = close + 1
        guard next < line.endIndex, line[next] == .init(ascii: "("),
              let end = Self.closing(.init(ascii: "("), .init(ascii: ")"), in: line, from: next)
        else {
            output.append(contentsOf: line[start...close])
            return next
        }
        appendInline(label, to: &output)
        var destination = Self.trimmed(line[(next + 1)..<end])
        if destination.first == .init(ascii: "<") {
            destination = destination.dropFirst().prefix { $0 != .init(ascii: ">") }
        } else {
            destination = destination.prefix { !$0.isSpace }
        }
        // Longer ones are embedded data, not addresses.
        if !destination.isEmpty, destination.count < 2_000 { links.append(String(decoding: destination, as: UTF8.self)) }
        return end + 1
    }

    private static func closing(_ open: UInt8, _ close: UInt8, in line: ArraySlice<UInt8>, from start: Int) -> Int? {
        var depth = 0
        for index in line[start...].indices {
            if line[index] == open { depth += 1 }
            if line[index] == close {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }

    private static func trimmed(_ bytes: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        guard let first = bytes.firstIndex(where: { !$0.isSpace }), let last = bytes.lastIndex(where: { !$0.isSpace }) else { return [] }
        return bytes[first...last]
    }
}

private extension UInt8 {
    static let space = UInt8(ascii: " ")
    static let newline = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")

    var isSpace: Bool { self == .space || self == UInt8(ascii: "\t") }
    /// Letters, digits and anything outside ASCII.
    var isWord: Bool {
        switch self {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"), 0x80...: true
        default: false
        }
    }
    var isPunctuation: Bool { self > .space && self < 0x7F && !isWord }
}
