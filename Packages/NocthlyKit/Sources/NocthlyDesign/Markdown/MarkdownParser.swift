import Foundation
import Markdown

/// Turns Markdown into blocks. While text only grows, as when a model is writing, it reads again just the last block.
nonisolated struct MarkdownParser {
    private(set) var blocks: [MarkdownBlock] = []
    private var source = ""
    /// Blocks that later text cannot change, and the byte where the rest starts.
    private var settledCount = 0
    private var tailOffset = 0
    /// A link definition may change blocks before and after it, so such a text is always read whole.
    private var definesLinks = false
    /// Size of the last piece given to the parser. Tests use it to prove the cache works.
    private(set) var lastParsedBytes = 0

    init() {}

    @discardableResult
    mutating func update(_ text: String) -> [MarkdownBlock] {
        guard text != source else { return blocks }
        var keep = 0
        var offset = 0
        if !definesLinks, text.utf8.count > source.utf8.count, text.utf8.starts(with: source.utf8),
           !Self.mayDefineLink(text.utf8.dropFirst(tailOffset)) {
            keep = settledCount
            offset = tailOffset
        } else {
            definesLinks = Self.mayDefineLink(text.utf8[...])
        }
        let piece = String(Substring(text.utf8.dropFirst(offset)))
        let parsed = Self.parse(piece)
        blocks = Array(blocks.prefix(keep)) + parsed.blocks
        settledCount = keep + parsed.settledCount
        tailOffset = offset + parsed.tailOffset
        lastParsedBytes = piece.utf8.count
        source = text
        return blocks
    }

    static func blocks(from text: String) -> [MarkdownBlock] {
        parse(text).blocks
    }

    /// Whether a line looks like `[name]: address`, on its own or inside a quote or a list.
    private static func mayDefineLink(_ bytes: Substring.UTF8View) -> Bool {
        let prefix = Set(" \t>-*+0123456789.)".utf8)
        var isAtStart = true
        var isCandidate = false
        var previous: UInt8 = 0
        for byte in bytes {
            if byte == 0x0A || byte == 0x0D {
                isAtStart = true
                isCandidate = false
            } else if isAtStart, !prefix.contains(byte) {
                isAtStart = false
                isCandidate = byte == UInt8(ascii: "[")
            } else if isCandidate, byte == UInt8(ascii: ":"), previous == UInt8(ascii: "]") {
                return true
            }
            previous = byte
        }
        return false
    }

    private static func parse(_ text: String) -> (blocks: [MarkdownBlock], settledCount: Int, tailOffset: Int) {
        let document = Document(parsing: text, options: .disableSmartOpts)
        let nodes = Array(document.children)
        var blocks: [MarkdownBlock] = []
        var firstBlock: [Int] = []
        for node in nodes {
            firstBlock.append(blocks.count)
            blocks += BlockBuilder.blocks(from: node, depth: 0)
        }
        // Everything before the last block that starts on a finished line is settled. An unfinished line may still
        // turn into something else: "#" is a heading and "#tag" is not.
        let lines = lineStarts(in: text)
        for index in nodes.indices.dropFirst().reversed() {
            guard let range = nodes[index].range, let previous = nodes[index - 1].range else { break }
            let line = range.lowerBound.line
            // A table and the paragraph right above it are read together.
            if line < lines.count, previous.upperBound.line < line { return (blocks, firstBlock[index], lines[line - 1]) }
        }
        return (blocks, 0, 0)
    }

    /// Byte where each line starts. Lines end like in CommonMark: \n, \r or \r\n.
    private static func lineStarts(in text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        var previous: UInt8 = 0
        for byte in text.utf8 {
            if previous == 0x0D, byte != 0x0A { starts.append(offset) }
            offset += 1
            if byte == 0x0A { starts.append(offset) }
            previous = byte
        }
        return starts
    }
}

private nonisolated enum BlockBuilder {
    /// Deeper nesting is flattened, so a hostile document cannot build an endless view tree.
    static let maximumDepth = 8

    static func blocks(from markup: any Markup, depth: Int) -> [MarkdownBlock] {
        guard depth < maximumDepth else {
            let text = InlineBuilder.plainText(of: markup)
            return text.isEmpty ? [] : [.paragraph(MarkdownText(runs: [MarkdownRun(text: text)]))]
        }
        switch markup {
        case let heading as Heading:
            return [.heading(level: heading.level, InlineBuilder.text(of: heading))]
        case let paragraph as Paragraph:
            return self.paragraph(paragraph)
        case let code as CodeBlock:
            let text = code.code.hasSuffix("\n") ? String(code.code.dropLast()) : code.code
            let language = code.language?.split(separator: " ").first.map(String.init)
            return [.code(language: language, text)]
        case let quote as BlockQuote:
            return [.quote(children(of: quote, depth: depth))]
        case let list as OrderedList:
            return [.list(MarkdownList(start: Int(list.startIndex), items: items(of: list, depth: depth)))]
        case let list as UnorderedList:
            return [.list(MarkdownList(start: nil, items: items(of: list, depth: depth)))]
        case let table as Table:
            return [.table(self.table(table))]
        case is ThematicBreak:
            return [.rule]
        case let html as HTMLBlock:
            let text = html.rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? [] : [.paragraph(MarkdownText(runs: [MarkdownRun(text: text)]))]
        default:
            return children(of: markup, depth: depth)
        }
    }

    private static func children(of markup: any Markup, depth: Int) -> [MarkdownBlock] {
        markup.children.flatMap { blocks(from: $0, depth: depth + 1) }
    }

    private static func paragraph(_ paragraph: Paragraph) -> [MarkdownBlock] {
        if paragraph.childCount == 1, let image = paragraph.child(at: 0) as? Image {
            return [.image(alt: InlineBuilder.plainText(of: image), url: InlineBuilder.link(image.source))]
        }
        let text = InlineBuilder.text(of: paragraph)
        return text.isEmpty ? [] : [.paragraph(text)]
    }

    private static func items(of list: any ListItemContainer, depth: Int) -> [MarkdownList.Item] {
        list.children.compactMap { $0 as? ListItem }.map { item in
            MarkdownList.Item(isChecked: item.checkbox.map { $0 == .checked }, blocks: children(of: item, depth: depth))
        }
    }

    private static func table(_ table: Table) -> MarkdownTable {
        let header: [MarkdownText] = table.head.children.map { InlineBuilder.text(of: $0) }
        let count = header.count
        func fit<Element>(_ values: [Element], filler: Element) -> [Element] {
            Array(values.prefix(count)) + Array(repeating: filler, count: max(count - values.count, 0))
        }
        return MarkdownTable(
            alignments: fit(table.columnAlignments.map {
                switch $0 {
                case .center: .center
                case .right: .trailing
                case .left, nil: .leading
                }
            }, filler: .leading),
            header: header,
            rows: table.body.children.map { row -> [MarkdownText] in
                fit(row.children.map { InlineBuilder.text(of: $0) }, filler: MarkdownText(runs: []))
            }
        )
    }
}

private nonisolated enum InlineBuilder {
    static func text(of container: any Markup) -> MarkdownText {
        var runs: [MarkdownRun] = []
        append(container.children, style: [], link: nil, to: &runs)
        return MarkdownText(runs: runs)
    }

    static func plainText(of markup: any Markup) -> String {
        if let text = (markup as? any PlainTextConvertibleMarkup)?.plainText { return text }
        return markup.children.map(plainText).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func link(_ address: String?) -> URL? {
        address.flatMap { URL(string: $0) }.flatMap { LinkPolicy.allows($0) ? $0 : nil }
    }

    private static func append(_ children: MarkupChildren, style: MarkdownRun.Style, link: URL?, to runs: inout [MarkdownRun]) {
        for child in children {
            switch child {
            case let text as Text:
                if link == nil {
                    for piece in LinkPolicy.split(text.string) { add(piece.text, style, piece.link, to: &runs) }
                } else {
                    add(text.string, style, link, to: &runs)
                }
            case let strong as Strong:
                append(strong.children, style: style.union(.bold), link: link, to: &runs)
            case let emphasis as Emphasis:
                append(emphasis.children, style: style.union(.italic), link: link, to: &runs)
            case let strike as Strikethrough:
                append(strike.children, style: style.union(.strikethrough), link: link, to: &runs)
            case let code as InlineCode:
                add(code.code, style.union(.code), link, to: &runs)
            case let anchor as Link:
                append(anchor.children, style: style, link: self.link(anchor.destination) ?? link, to: &runs)
            case let image as Image:
                let alt = plainText(of: image)
                add(alt.isEmpty ? image.source ?? "" : alt, style, self.link(image.source) ?? link, to: &runs)
            case is SoftBreak:
                add(" ", style, link, to: &runs)
            case is LineBreak:
                add("\n", style, link, to: &runs)
            case let html as InlineHTML:
                let isBreak = html.rawHTML.lowercased().hasPrefix("<br")
                add(isBreak ? "\n" : html.rawHTML, style, link, to: &runs)
            default:
                append(child.children, style: style, link: link, to: &runs)
            }
        }
    }

    private static func add(_ text: String, _ style: MarkdownRun.Style, _ link: URL?, to runs: inout [MarkdownRun]) {
        guard !text.isEmpty else { return }
        if let last = runs.last, last.style == style, last.link == link {
            runs[runs.count - 1].text += text
        } else {
            runs.append(MarkdownRun(text: text, style: style, link: link))
        }
    }
}
