import Foundation

/// How one line looks: the styles of its characters and what is drawn around them.
nonisolated struct LineStyle: Hashable, Sendable {
    /// Positions count from the start of the document. Parts without a style of their own are left out.
    var runs: [StyleRun] = []
    var links: [InlineLayout.Link] = []
    /// Inline code, to draw a surface behind it.
    var codeSpans: [Range<Int>] = []

    static func make(for index: Int, in document: MarkdownDocument) -> LineStyle {
        let line = document.lines[index]
        let units = document.units
        var painter = StylePainter()
        var style = LineStyle()

        painter.paint(line.start..<line.start + line.quoteEnd, .hidden)
        let marker = line.start + line.markerStart..<line.start + line.contentStart
        switch line.kind {
        case .blank:
            break
        case .divider, .fenceOpen, .fenceClose, .tableDelimiter:
            painter.paint(marker.lowerBound..<line.textEnd, .syntax)
        case .code:
            if case .code(let fence) = line.entry {
                fence.language?.paint(units, line.content, from: fence.carry, with: &painter)
            }
        case .heading:
            painter.paint(marker, .syntax)
            style.addInline(of: line, in: units, with: &painter)
        case .item(let item):
            painter.paint(marker, item.number == nil ? .hidden : .number)
            if item.isDone != nil, item.number != nil { painter.paint(taskBox(of: line, in: units), .hidden) }
            if item.isDone == true { painter.paint(line.content, .done) }
            style.addInline(of: line, in: units, with: &painter)
        case .tableHeader, .tableRow:
            for index in TableRow.pipes(in: units, line.content) { painter.paint(index..<index + 1, .syntax) }
            style.addInline(of: line, in: units, with: &painter)
        case .paragraph:
            style.addInline(of: line, in: units, with: &painter)
        }
        style.runs = painter.runs()
        return style
    }

    private mutating func addInline(of line: MarkdownLine, in units: [UInt16], with painter: inout StylePainter) {
        let layout = InlineScanner.scan(units, line.content)
        layout.paint(with: &painter)
        links = layout.links
        codeSpans = layout.spans.filter { $0.format == .code }.map(\.outer)
    }

    /// `[ ] `, with the space after it.
    static func taskBox(of line: MarkdownLine, in units: [UInt16]) -> Range<Int> {
        var lower = line.start + line.contentStart
        while lower > line.start, units[lower - 1] != Unit.openBracket { lower -= 1 }
        return lower - 1..<line.start + line.contentStart
    }

    /// The image of a line that has one. Only the first is shown.
    static func image(of links: [InlineLayout.Link], in units: [UInt16]) -> (path: String, range: Range<Int>)? {
        for link in links {
            if case .image(let address) = link.target, !address.isEmpty {
                let path = units.string(address)
                return (path.removingPercentEncoding ?? path, link.outer)
            }
        }
        return nil
    }

    static func imagePath(of links: [InlineLayout.Link], in units: [UInt16]) -> String? { image(of: links, in: units)?.path }
}

nonisolated extension MarkdownDocument {
    /// The lines that show a picture, and its path.
    var pictures: [(line: Int, path: String)] {
        lines.indices.compactMap { index in
            guard !lines[index].isCode, units[lines[index].content].contains(Unit.exclamation) else { return nil }
            return LineStyle.imagePath(of: LineStyle.make(for: index, in: self).links, in: units).map { (index, $0) }
        }
    }

    /// What a click on a position would open.
    func link(at position: Int) -> InlineLayout.Link? {
        let index = lineIndex(at: position)
        guard !lines[index].isCode else { return nil }
        return InlineScanner.scan(units, lines[index].content).links.first { $0.outer.contains(position) }
    }

    func target(of link: InlineLayout.Link) -> EditorLinkTarget? {
        switch link.target {
        case .note(let range):
            return .note(title: units.string(units.trimmingBlanks(range)))
        case .web(let range):
            let address = units.string(range).trimmingCharacters(in: .whitespaces)
            guard !address.isEmpty else { return nil }
            // "example.com" was meant as a web address, not as a file.
            let hasScheme = address.contains("://") || address.lowercased().hasPrefix("mailto:")
            let isDomain = !hasScheme && !address.contains(":") && address.contains(".") && !address.hasPrefix("/") && !address.hasPrefix(".")
            return URL(string: isDomain ? "https://" + address : address).map(EditorLinkTarget.web)
        case .image:
            return nil
        }
    }
}
