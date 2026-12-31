import Foundation

/// A quick look at the HTML that came with a copy: what it says, and whether it looks like more than plain text. Browsers
/// send HTML with everything, and most of the time it only repeats the font of the page.
struct HTMLGlance {
    /// What a person reads in it.
    private(set) var text = ""
    /// Emphasis, links, lists, tables, images, or colours and sizes that change along the way.
    private(set) var isFormatted = false
    /// The words of the link, when everything is inside of one.
    var linkText: String? {
        links == 1 && !hasTextOutside ? text.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    private var links = 0
    private var openLinks = 0
    private var hasTextOutside = false
    private var cells = 0
    private var looks: [String: Set<String>] = [:]

    init(_ html: String) {
        var rest = html[...]
        while let next = rest.first {
            guard next == "<" else {
                let end = rest.firstIndex(of: "<") ?? rest.endIndex
                read(rest[..<end])
                rest = rest[end...]
                continue
            }
            if rest.hasPrefix("<!--") {
                rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
                continue
            }
            let end = Self.end(ofTagIn: rest)
            let tag = Tag(rest[..<end])
            rest = rest[end...]
            if ["style", "script", "title"].contains(tag.name), !tag.isClosing {
                rest = rest.range(of: "</" + tag.name, options: .caseInsensitive).map { rest[$0.lowerBound...] } ?? ""
            } else {
                read(tag)
            }
        }
        if cells > 1 || looks.values.contains(where: { $0.count > 1 }) { isFormatted = true }
    }

    /// After the ">", which can also be in the middle of what is between quotes.
    private static func end(ofTagIn html: Substring) -> Substring.Index {
        var quote: Character?
        for index in html.indices {
            let character = html[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                return html.index(after: index)
            }
        }
        return html.endIndex
    }

    // MARK: Text

    private mutating func read(_ piece: Substring) {
        // Line ends in the source are only spaces.
        var words = piece.contains("&") ? Self.decoded(piece) : String(piece)
        words = String(words.map { $0.isNewline || $0 == "\t" ? " " : $0 })
        if words.allSatisfy(\.isWhitespace) {
            guard let last = text.last, !last.isWhitespace else { return }
            text += " "
        } else {
            text += words
            if openLinks == 0 { hasTextOutside = true }
        }
    }

    private static let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}"]

    private static func decoded(_ text: Substring) -> String {
        var result = "", rest = text
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else {
                result += "&"
                rest = rest.dropFirst()
                continue
            }
            let name = rest[rest.index(after: start)..<end]
            let code = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let known = names[String(name)] ?? code.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) {
                result += known
            } else {
                result += rest[...end]
            }
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }

    // MARK: Tags

    private struct Tag {
        var name: String
        var isClosing: Bool
        var attributes: Substring

        init(_ source: Substring) {
            var rest = source.dropFirst()
            isClosing = rest.first == "/"
            if isClosing { rest = rest.dropFirst() }
            let name = rest.prefix { $0.isLetter || $0.isNumber }
            self.name = name.lowercased()
            attributes = rest[name.endIndex...]
        }

        func value(of attribute: String) -> String? {
            guard let found = attributes.range(of: attribute + "=", options: .caseInsensitive) else { return nil }
            let value = attributes[found.upperBound...]
            guard let quote = value.first, quote == "\"" || quote == "'" else { return String(value.prefix { !$0.isWhitespace && $0 != ">" }) }
            return String(value.dropFirst().prefix { $0 != quote })
        }

        /// Of the `style` attribute, in lowercase.
        var style: [(property: String, value: String)] {
            guard let style = value(of: "style") else { return [] }
            return HTMLGlance.decoded(style[...]).lowercased().split(separator: ";").compactMap { rule in
                guard let colon = rule.firstIndex(of: ":") else { return nil }
                return (
                    rule[..<colon].trimmingCharacters(in: .whitespaces),
                    rule[rule.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                )
            }
        }
    }

    private static let blocks: Set<String> = [
        "p", "div", "br", "tr", "li", "ul", "ol", "table", "pre", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "header",
    ]
    private static let emphasis: Set<String> = ["b", "strong", "i", "em"]
    private static let telling: Set<String> = [
        "u", "s", "strike", "del", "ins", "mark", "code", "pre", "kbd", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "sup",
        "sub", "img", "hr",
    ]

    private mutating func read(_ tag: Tag) {
        if Self.blocks.contains(tag.name), let last = text.last, !last.isNewline { text += "\n" }
        guard !tag.isClosing else {
            if tag.name == "a" { openLinks = max(openLinks - 1, 0) }
            if tag.name == "td" || tag.name == "th", text.last.map({ !$0.isWhitespace }) == true { text += "\t" }
            return
        }
        if Self.telling.contains(tag.name) { isFormatted = true }
        if tag.name == "td" || tag.name == "th" { cells += 1 }
        if tag.name == "a", tag.value(of: "href") != nil {
            links += 1
            openLinks += 1
            isFormatted = true
        }
        // Some apps wrap everything in a <b> that is not bold.
        var isBold = Self.emphasis.contains(tag.name)
        for (property, value) in tag.style {
            switch property {
            case "font-weight":
                if value == "normal" || value == "400" { isBold = false }
                if value.hasPrefix("bold") || (Int(value) ?? 0) >= 600 { isBold = true }
            case "font-style": if value.hasPrefix("italic") || value.hasPrefix("oblique") { isFormatted = true }
            case "text-decoration", "text-decoration-line":
                if value.contains("underline") || value.contains("line-through") { isFormatted = true }
            case "color", "background-color", "font-size":
                if !["inherit", "initial", "transparent", "unset", "currentcolor"].contains(value) { looks[property, default: []].insert(value) }
            default: break
            }
        }
        if isBold { isFormatted = true }
    }
}
