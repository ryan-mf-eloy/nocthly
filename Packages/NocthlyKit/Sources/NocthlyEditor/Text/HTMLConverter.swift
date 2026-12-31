import Foundation

/// Turns the HTML that other apps put on the pasteboard into Markdown. It reads what notes need: headings, lists,
/// links, emphasis, code, quotes and tables. Everything else becomes plain text, and nothing is ever loaded.
nonisolated enum HTMLConverter {
    /// - Returns: `nil` when there is no formatting worth keeping, so the plain text of the pasteboard is better.
    static func markdown(from html: String) -> String? {
        guard html.utf8.count <= 2_000_000 else { return nil }
        var reader = Reader(html: fragment(of: html))
        reader.read()
        return reader.finish()
    }

    private static func fragment(of html: String) -> Substring {
        guard let start = html.range(of: "<!--StartFragment-->"),
              let end = html.range(of: "<!--EndFragment-->", range: start.upperBound..<html.endIndex) else { return html[...] }
        return html[start.upperBound..<end.lowerBound]
    }

    // MARK: - Text

    private struct Run {
        var text: String
        var style: Style
        var link: String?
    }

    private struct Style: OptionSet {
        var rawValue: Int
        static let bold = Style(rawValue: 1)
        static let italic = Style(rawValue: 2)
        static let strikethrough = Style(rawValue: 4)
        static let code = Style(rawValue: 8)
    }

    /// Joins the runs, with the markers next to the words: `** a**` would not be bold.
    private static func inline(_ runs: [Run]) -> String {
        var merged: [Run] = []
        for run in runs where !run.text.isEmpty {
            if let last = merged.last, last.link == run.link, last.style == run.style || run.text.allSatisfy(\.isWhitespace) {
                merged[merged.count - 1].text += run.text
            } else {
                merged.append(run)
            }
        }
        var result = ""
        for run in merged {
            let words = run.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { result += run.text; continue }
            let leading = run.text.prefix(while: \.isWhitespace)
            let trailing = run.text.reversed().prefix(while: \.isWhitespace).reversed()
            var text = words
            if run.style.contains(.code) {
                text = text.contains("`") ? "`` \(text) ``" : "`\(text)`"
            }
            if run.style.contains(.strikethrough) { text = "~~\(text)~~" }
            if run.style.contains(.italic) { text = "*\(text)*" }
            if run.style.contains(.bold) { text = "**\(text)**" }
            if let link = run.link, link != words { text = "[\(text)](\(link))" }
            result += leading + text + String(trailing)
        }
        return result
    }

    // MARK: - Reading

    private struct List {
        var number: Int?
        var indent: String
    }

    private struct Reader {
        private var rest: Substring
        private var blocks: [(text: String, isTight: Bool)] = []
        private var runs: [Run] = []
        private var hasFormatting = false

        private var styles: [(tag: String, style: Style)] = []
        private var links: [String?] = []
        private var lists: [List] = []
        private var itemMarker: String?
        private var quoteDepth = 0
        private var heading = 0
        private var code: (language: String, text: String)?
        private var table: [[String]]?
        private var isInCell = false
        private var keepsSpaces = 0
        private var spaceKeepers: [String] = []
        private var isSourceCode = false

        init(html: Substring) { rest = html }

        mutating func read() {
            while let open = rest.firstIndex(of: "<") {
                add(text: rest[..<open])
                rest = rest[open...]
                if rest.hasPrefix("<!--") {
                    rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
                } else {
                    readTag()
                }
            }
            add(text: rest)
        }

        mutating func finish() -> String? {
            flush()
            guard hasFormatting, !isSourceCode else { return nil }
            var result = ""
            var wasTight = false
            for block in blocks {
                if !result.isEmpty { result += wasTight && block.isTight ? "\n" : "\n\n" }
                result += block.text
                wasTight = block.isTight
            }
            return result.isEmpty ? nil : result
        }

        private mutating func readTag() {
            let body = rest.dropFirst()
            guard let first = body.first, first.isLetter || first == "/" || first == "!" || first == "?" else {
                add(text: "<")
                rest = body
                return
            }
            // A quoted attribute may contain ">".
            var quote: Character?
            var end = body.startIndex
            while end < body.endIndex {
                let character = body[end]
                if let open = quote {
                    if character == open { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    break
                }
                end = body.index(after: end)
            }
            let tag = body[..<end]
            rest = end < body.endIndex ? body[body.index(after: end)...] : ""
            let isClosing = tag.hasPrefix("/")
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
            if isClosing { close(name) } else { open(name, attributes: tag.dropFirst(name.count)) }
            if !isClosing, ["style", "script", "head", "title", "template", "noscript", "svg"].contains(name), !tag.hasSuffix("/") {
                let end = rest.range(of: "</\(name)", options: .caseInsensitive)
                rest = end.map { rest[$0.lowerBound...] } ?? ""
            }
        }

        private mutating func open(_ name: String, attributes: Substring) {
            let css = attribute("style", in: attributes)?.lowercased().filter { $0 != " " } ?? ""
            if css.contains("white-space:pre;"), css.contains("monospace") || css.contains("font-family:menlo") { isSourceCode = true }
            switch name {
            case "p", "div", "section", "article", "header", "footer", "main", "figure", "figcaption", "address", "dl", "dt", "dd":
                breakBlock()
            case "br": if code != nil { code?.text += "\n" } else { runs.append(Run(text: "\n", style: [])) }
            case "hr":
                flush()
                append("---")
                hasFormatting = true
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                heading = Int(name.dropFirst()) ?? 1
            case "ul", "ol":
                flush()
                let start = attribute("start", in: attributes).flatMap { Int($0) } ?? 1
                let parent = lists.last
                let width = parent.map { $0.number.map { "\($0). ".count } ?? 2 } ?? 0
                lists.append(List(number: name == "ol" ? start : nil, indent: (parent?.indent ?? "") + String(repeating: " ", count: width)))
            case "li":
                flush()
                guard let list = lists.last else { itemMarker = "- "; break }
                itemMarker = list.number.map { "\($0). " } ?? "- "
                if let checked = attribute("aria-checked", in: attributes) { itemMarker? += checked == "true" ? "[x] " : "[ ] " }
            case "input":
                guard attribute("type", in: attributes)?.lowercased() == "checkbox", runs.isEmpty, itemMarker?.hasSuffix("] ") == false else { break }
                itemMarker? += attributes.lowercased().contains("checked") ? "[x] " : "[ ] "
            case "blockquote":
                flush()
                quoteDepth += 1
            case "pre":
                flush()
                code = ("", "")
            case "table":
                flush()
                table = []
            case "tr": table?.append([])
            case "td", "th":
                runs = []
                isInCell = true
            case "a": links.append(attribute("href", in: attributes).flatMap(Self.link))
            case "b", "strong": styles.append((name, css.contains("font-weight:normal") || css.contains("font-weight:400") ? [] : .bold))
            case "i", "em", "cite": styles.append((name, css.contains("font-style:normal") ? [] : .italic))
            case "s", "del", "strike": styles.append((name, .strikethrough))
            case "code", "kbd", "samp", "tt":
                if code != nil {
                    let language = attribute("class", in: attributes)?.split(separator: " ").first { $0.hasPrefix("language-") }
                    if let language, code?.language.isEmpty == true { code?.language = String(language.dropFirst("language-".count)) }
                }
                styles.append((name, .code))
            case "span", "font": styles.append((name, Self.style(of: css)))
            default: break
            }
            if css.contains("white-space:pre"), ["span", "p", "div"].contains(name) {
                spaceKeepers.append(name)
                keepsSpaces += 1
            }
        }

        private mutating func close(_ name: String) {
            switch name {
            case "p", "div", "section", "article", "header", "footer", "main", "figure", "figcaption", "address", "dl", "dt", "dd":
                breakBlock()
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                heading = 0
            case "li":
                flush()
                itemMarker = nil
                if let last = lists.indices.last, let number = lists[last].number { lists[last].number = number + 1 }
            case "ul", "ol":
                flush()
                _ = lists.popLast()
                // A list inside an item leaves the rest of the item without a marker of its own.
                itemMarker = nil
            case "blockquote":
                flush()
                quoteDepth = max(quoteDepth - 1, 0)
            case "pre": finishCode()
            case "td", "th":
                guard isInCell else { break }
                let text = HTMLConverter.inline(runs).split(whereSeparator: \.isNewline).joined(separator: " ")
                if let row = table?.indices.last { table?[row].append(text.trimmingCharacters(in: .whitespaces)) }
                runs = []
                isInCell = false
            case "table": finishTable()
            case "a": _ = links.popLast()
            case "b", "strong", "i", "em", "cite", "s", "del", "strike", "code", "kbd", "samp", "tt", "span", "font":
                if let index = styles.lastIndex(where: { $0.tag == name }) { styles.remove(at: index) }
            default: break
            }
            if let index = spaceKeepers.lastIndex(of: name) {
                spaceKeepers.remove(at: index)
                keepsSpaces -= 1
            }
        }

        private mutating func add(text raw: Substring) {
            guard !raw.isEmpty else { return }
            let text = Self.decodingEntities(raw)
            if code != nil {
                code?.text += text
                return
            }
            // Spaces between rows and between items are only the layout of the source.
            if table != nil, !isInCell { return }
            let style = styles.reduce(into: Style()) { $0.formUnion($1.style) }
            let link = links.last ?? nil
            var clean = text
            if keepsSpaces == 0 {
                clean = ""
                var lastIsSpace = runs.last.map { $0.text.last?.isWhitespace ?? false } ?? true
                for character in text {
                    let isSpace = character == " " || character == "\n" || character == "\t" || character == "\r" || character == "\r\n"
                    if isSpace, lastIsSpace { continue }
                    clean.append(isSpace ? " " : character)
                    lastIsSpace = isSpace
                }
            }
            clean = clean.replacing("\u{A0}", with: " ")
            guard !clean.isEmpty else { return }
            runs.append(Run(text: clean, style: style, link: link))
        }

        // MARK: - Blocks

        /// A `div` or `p` inside a cell or right after a marker does not start another block.
        private mutating func breakBlock() {
            if isInCell {
                if !runs.isEmpty { runs.append(Run(text: " ", style: [])) }
            } else {
                flush()
            }
        }

        private mutating func flush() {
            guard code == nil, table == nil else { return }
            var text = HTMLConverter.inline(runs)
            let isFormatted = runs.contains { ($0.style != [] || $0.link != nil) && !$0.text.allSatisfy(\.isWhitespace) }
            runs = []
            text = text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n").trimmingCharacters(in: .newlines)
            guard !text.isEmpty else { return }
            if isFormatted || heading > 0 || !lists.isEmpty || quoteDepth > 0 { hasFormatting = true }
            if heading > 0 {
                // A heading is already bold.
                let words = text.replacing("**", with: "").split(whereSeparator: \.isNewline).joined(separator: " ")
                append(String(repeating: "#", count: heading) + " " + words)
            } else if let marker = itemMarker {
                let indent = lists.last?.indent ?? ""
                let hanging = indent + String(repeating: " ", count: marker.hasPrefix("- ") ? 2 : marker.prefix { $0 != " " }.count + 1)
                append(indent + marker + text.replacing("\n", with: "\n" + hanging), isTight: true)
                itemMarker = ""
            } else {
                append(text)
            }
        }

        private mutating func append(_ text: String, isTight: Bool = false) {
            var text = text
            // More text of the same item.
            if itemMarker == "", !isTight, let list = lists.last {
                let indent = list.indent + String(repeating: " ", count: list.number.map { "\($0). ".count } ?? 2)
                text = indent + text.replacing("\n", with: "\n" + indent)
            } else if isTight, itemMarker == "" {
                let indent = (lists.last?.indent ?? "") + "  "
                text = indent + text.drop { $0 == " " }
            }
            if quoteDepth > 0 {
                let prefix = String(repeating: "> ", count: quoteDepth)
                text = prefix + text.replacing("\n", with: "\n" + prefix)
            }
            blocks.append((text, isTight))
        }

        private mutating func finishCode() {
            guard let block = code else { return }
            code = nil
            let text = block.text.replacing("\r\n", with: "\n").trimmingCharacters(in: .newlines)
            guard !text.isEmpty else { return }
            hasFormatting = true
            append("```\(block.language)\n\(text)\n```")
        }

        private mutating func finishTable() {
            let rows = (table ?? []).filter { !$0.isEmpty }
            table = nil
            guard let columns = rows.map(\.count).max() else { return }
            hasFormatting = true
            // Mail and old pages use tables only to place things.
            append(columns > 1 ? TableEditing.markdown(rows: rows) : rows.map { $0.joined(separator: " ") }.joined(separator: "\n\n"))
        }

        // MARK: - Attributes

        private static func style(of css: String) -> Style {
            var style = Style()
            if ["font-weight:bold", "font-weight:600", "font-weight:700", "font-weight:800", "font-weight:900"].contains(where: css.contains) {
                style.insert(.bold)
            }
            if css.contains("font-style:italic") { style.insert(.italic) }
            if css.contains("line-through") { style.insert(.strikethrough) }
            return style
        }

        private static func link(_ address: String) -> String? {
            let address = decodingEntities(address[...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard PasteRules.isAddress(address) else { return nil }
            return address.replacing("(", with: "%28").replacing(")", with: "%29")
        }

        private func attribute(_ name: String, in attributes: Substring) -> String? {
            var rest = attributes
            while let found = rest.range(of: name, options: .caseInsensitive) {
                let isWhole = found.lowerBound == attributes.startIndex || attributes[attributes.index(before: found.lowerBound)].isWhitespace
                let after = rest[found.upperBound...].drop(while: \.isWhitespace)
                rest = rest[found.upperBound...]
                guard isWhole, after.first == "=" else { continue }
                let value = after.dropFirst().drop(while: \.isWhitespace)
                if let quote = value.first, quote == "\"" || quote == "'" {
                    return String(value.dropFirst().prefix { $0 != quote })
                }
                return String(value.prefix { !$0.isWhitespace && $0 != "/" })
            }
            return nil
        }

        private static let entities: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "ndash": "–", "mdash": "—", "hellip": "…",
            "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "bull": "•", "middot": "·",
            "copy": "©", "reg": "®", "trade": "™", "deg": "°", "euro": "€", "times": "×", "rarr": "→", "larr": "←",
            "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "atilde": "ã", "otilde": "õ", "acirc": "â",
            "ecirc": "ê", "ocirc": "ô", "agrave": "à", "ccedil": "ç", "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó",
            "Uacute": "Ú", "Atilde": "Ã", "Otilde": "Õ", "Acirc": "Â", "Ecirc": "Ê", "Ocirc": "Ô", "Agrave": "À", "Ccedil": "Ç",
            "ntilde": "ñ", "uuml": "ü", "ouml": "ö", "auml": "ä",
        ]

        static func decodingEntities(_ text: Substring) -> String {
            guard text.contains("&") else { return String(text) }
            var result = ""
            var rest = text
            while let start = rest.firstIndex(of: "&") {
                result += rest[..<start]
                rest = rest[rest.index(after: start)...]
                let name = rest.prefix(10).prefix { $0 != ";" && $0 != "&" && !$0.isWhitespace }
                let end = name.endIndex
                guard end < rest.endIndex, rest[end] == ";", let character = character(named: name) else {
                    result += "&"
                    continue
                }
                result += character
                rest = rest[rest.index(after: end)...]
            }
            return result + rest
        }

        private static func character(named name: Substring) -> String? {
            guard name.hasPrefix("#") else { return entities[String(name)] }
            let digits = name.dropFirst()
            let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
    }
}
