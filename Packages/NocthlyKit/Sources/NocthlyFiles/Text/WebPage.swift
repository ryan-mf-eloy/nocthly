import Foundation

/// The text of an HTML page as Markdown. Nothing in it runs, loads or is asked from anywhere: this only looks at the bytes.
struct WebPage {
    /// Their content is not for reading.
    private static let hidden: Set<String> = [
        "script", "style", "noscript", "template", "svg", "math", "iframe", "object", "canvas", "video", "audio", "select", "button", "head",
    ]
    private static let blocks: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "ul", "ol", "dl", "dt", "dd", "table", "figure",
        "figcaption", "blockquote", "form", "fieldset", "address", "hr", "body", "details", "summary",
    ]
    /// These hold plain text until their own end, whatever is in it.
    private static let raw: Set<String> = ["script", "style", "title", "textarea", "noscript", "iframe", "template"]

    private struct Table { var rows: [[String]] = [], isCell = false }

    private(set) var title = ""
    private var output = ""
    private var tables: [Table] = []
    /// Tables too deep inside others to be told apart. Their text goes in the cell around them.
    private var buriedTables = 0
    private static let deepestTable = 8
    private var hiddenBy: (name: String, depth: Int)?
    private var isPreformatted = false
    private var lists: [(isOrdered: Bool, count: Int)] = []

    static func text(_ html: String, pace: Pace = Pace()) throws -> String {
        var page = WebPage()
        try page.read(html, pace: pace)
        let text = page.output.replacing(#/[ \t]+\n/#, with: "\n").replacing(#/\n{3,}/#, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return page.title.isEmpty || text.hasPrefix("# ") ? text : "# \(page.title)\n\n\(text)"
    }

    // MARK: Tags

    private mutating func read(_ html: String, pace: Pace) throws {
        let bytes = Array(html.utf8)
        var position = 0, count = 0
        while position < bytes.count, output.utf8.count < ReadingLimits.characters {
            count += 1
            if count % 4096 == 0 { try pace.check() }
            guard bytes[position] == UInt8(ascii: "<"), position + 1 < bytes.count, Self.beginsTag(bytes[position + 1]) else {
                let next = bytes[(position + 1)...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.endIndex
                add(Self.decoded(bytes[position..<next]))
                position = next
                continue
            }
            if bytes[position...].starts(with: "<!--".utf8) {
                position = Self.end(of: "-->", in: bytes, from: position + 4)
                continue
            }
            let end = Self.tagEnd(in: bytes, from: position + 1)
            let inside = bytes[min(position + 1, end)..<end]
            position = min(end + 1, bytes.count)
            let isEnd = inside.first == UInt8(ascii: "/")
            let name = String(decoding: (isEnd ? inside.dropFirst() : inside).prefix { Self.isNamePart($0) }, as: UTF8.self).lowercased()
            if isEnd { close(name) } else {
                let isEmpty = inside.last == UInt8(ascii: "/")
                if Self.raw.contains(name), !isEmpty {
                    let close = Self.end(of: "</\(name)", in: bytes, from: position)
                    if name == "title", title.isEmpty, hiddenBy == nil || hiddenBy?.name == "head" {
                        title = Self.decoded(bytes[position..<max(position, close - name.utf8.count - 2)]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    }
                    position = min(Self.tagEnd(in: bytes, from: close) + 1, bytes.count)
                } else {
                    open(name, String(decoding: inside, as: UTF8.self), isEmpty: isEmpty)
                }
            }
        }
        buriedTables = 0
        while !tables.isEmpty {
            try pace.check()
            close("table")
        }
    }

    private mutating func open(_ name: String, _ tag: String, isEmpty: Bool) {
        if let hidden = hiddenBy {
            if hidden.name == name, !isEmpty { hiddenBy = (name, hidden.depth + 1) }
            // Many pages never close their head.
            if hidden.name == "head", name == "body" { hiddenBy = nil }
            return
        }
        switch name {
        case _ where Self.hidden.contains(name): if !isEmpty { hiddenBy = (name, 1) }
        case "br": line()
        case "h1", "h2", "h3", "h4", "h5", "h6":
            block()
            if tables.isEmpty { output += String(repeating: "#", count: Int(name.dropFirst()) ?? 1) + " " }
        case "ul", "ol":
            if lists.isEmpty { block() } else { line() }
            lists.append((name == "ol", 0))
        case "li":
            line()
            guard let last = lists.indices.last else { return output += "- " }
            lists[last].count += 1
            output += String(repeating: "  ", count: min(last, 8)) + (lists[last].isOrdered ? "\(lists[last].count). " : "- ")
        case "pre":
            block()
            isPreformatted = true
        case "img":
            if let words = Self.attribute("alt", in: tag), !words.isEmpty { add("[image: \(words)]") }
        case "table":
            block()
            if tables.count < Self.deepestTable { tables.append(Table()) } else { buriedTables += 1 }
        // Of a table that is only text in the cell of another.
        case "tr" where buriedTables > 0, "td" where buriedTables > 0, "th" where buriedTables > 0: line()
        case "tr": if let last = tables.indices.last { tables[last].rows.append([]) }
        case "td", "th":
            guard let last = tables.indices.last else { return }
            if tables[last].rows.isEmpty { tables[last].rows.append([]) }
            tables[last].rows[tables[last].rows.count - 1].append("")
            tables[last].isCell = true
        case _ where Self.blocks.contains(name): block()
        default: break
        }
    }

    private mutating func close(_ name: String) {
        if let hidden = hiddenBy {
            if hidden.name == name { hiddenBy = hidden.depth > 1 ? (name, hidden.depth - 1) : nil }
            return
        }
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6": block()
        case "ul", "ol":
            _ = lists.popLast()
            if lists.isEmpty { block() }
        case "pre":
            isPreformatted = false
            block()
        case "td" where buriedTables > 0, "th" where buriedTables > 0: line()
        case "td", "th": if let last = tables.indices.last { tables[last].isCell = false }
        case "table" where buriedTables > 0:
            buriedTables -= 1
            block()
        case "table":
            guard let table = tables.popLast() else { return }
            let rows = table.rows.filter { $0.contains { !$0.allSatisfy(\.isWhitespace) } }
            // Old pages use tables to place things, one beside the other.
            let isLayout = rows.allSatisfy { $0.count == 1 }
            add(isLayout ? rows.map { $0[0].trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n") : MarkdownTable.text(rows), asIs: true)
            block()
        case _ where Self.blocks.contains(name): block()
        default: break
        }
    }

    // MARK: Text

    private mutating func add(_ text: String, asIs: Bool = false) {
        guard hiddenBy == nil else { return }
        var text = text
        if !isPreformatted, !asIs {
            // Spaces of any kind read as one, and none at the start of a line.
            let isAtStart = current.last.map(\.isWhitespace) ?? true
            let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !words.isEmpty else { return isAtStart || text.isEmpty ? () : append(" ") }
            text = (text.first?.isWhitespace == true && !isAtStart ? " " : "") + words + (text.last?.isWhitespace == true ? " " : "")
        }
        append(text)
    }

    private var current: String {
        guard let table = tables.last else { return output }
        return table.isCell ? table.rows.last?.last ?? "" : " "
    }

    private mutating func append(_ text: String) {
        guard let last = tables.indices.last else { return output += text }
        // Text between the cells is only how the page was written.
        guard tables[last].isCell, let row = tables[last].rows.indices.last, let cell = tables[last].rows[row].indices.last else { return }
        tables[last].rows[row][cell] += text
    }

    private mutating func line() { if !current.isEmpty, !current.hasSuffix("\n") { append("\n") } }

    private mutating func block() {
        guard tables.isEmpty else { return line() }
        guard !output.isEmpty, !output.hasSuffix("\n\n") else { return }
        output += output.hasSuffix("\n") ? "\n" : "\n\n"
    }

    // MARK: Bytes

    private static func beginsTag(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte) || byte == UInt8(ascii: "/") || byte == UInt8(ascii: "!") || byte == UInt8(ascii: "?")
    }

    private static func isNamePart(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 }

    private static func tagEnd(in bytes: [UInt8], from start: Int) -> Int {
        var end = start, quote: UInt8?
        while end < bytes.count {
            let byte = bytes[end]
            if let open = quote { if byte == open { quote = nil } }
            else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'"), end > start, bytes[end - 1] == UInt8(ascii: "=") { quote = byte }
            else if byte == UInt8(ascii: ">") { return end }
            end += 1
        }
        return end
    }

    /// Right after `mark`, in capitals or not, or the end of the page.
    private static func end(of mark: String, in bytes: [UInt8], from start: Int) -> Int {
        let mark = Array(mark.utf8)
        var position = start
        while position + mark.count <= bytes.count {
            if bytes[position] == mark[0], zip(mark, bytes[position...]).allSatisfy({ $0 == $1 || (97...122).contains($0) && $0 == $1 | 32 }) {
                return position + mark.count
            }
            position += 1
        }
        return bytes.count
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let start = tag.range(of: " \(name)=", options: .caseInsensitive)?.upperBound, start < tag.endIndex else { return nil }
        let quote = tag[start]
        let value = quote == "\"" || quote == "'" ? tag[tag.index(after: start)...].prefix { $0 != quote } : tag[start...].prefix { !$0.isWhitespace && $0 != ">" }
        return decoded(Array(value.utf8)[...]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func decoded(_ bytes: ArraySlice<UInt8>) -> String {
        CharacterReference.replaced(in: String(decoding: bytes, as: UTF8.self)) { names[$0] }
    }

    /// Those that pages still use now that they are written in Unicode, and the letters of older ones in the languages of the app.
    private static let names: [String: String] = {
        var names = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "shy": "", "copy": "©", "reg": "®", "trade": "™", "deg": "°",
            "hellip": "…", "mdash": "—", "ndash": "–", "bull": "•", "middot": "·", "laquo": "«", "raquo": "»", "lsquo": "‘", "rsquo": "’",
            "ldquo": "“", "rdquo": "”", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "sect": "§", "para": "¶", "times": "×", "divide": "÷",
            "plusmn": "±", "frac12": "½", "ordf": "ª", "ordm": "º", "larr": "←", "rarr": "→", "ensp": " ", "emsp": " ", "thinsp": " ", "zwnj": "", "zwj": "",
        ]
        let marks = ["acute": "\u{301}", "grave": "\u{300}", "circ": "\u{302}", "tilde": "\u{303}", "uml": "\u{308}", "cedil": "\u{327}"]
        for (name, mark) in marks {
            for letter in "aeiouncyAEIOUNCY" { names["\(letter)\(name)"] = "\(letter)\(mark)".precomposedStringWithCanonicalMapping }
        }
        return names
    }()
}

/// A page saved by Safari, which keeps the HTML and everything around it in a property list.
enum WebArchive {
    static func html(in data: Data) -> String? {
        guard let archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let main = archive["WebMainResource"] as? [String: Any], let bytes = main["WebResourceData"] as? Data else { return nil }
        return TextDecoding.text(bytes)
    }
}
