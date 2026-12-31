import AppKit

/// Builds what the screen shows for one line of the note. The stored text stays plain, so undo and input methods
/// never see the styles.
struct ParagraphStyler {
    let theme: EditorTheme
    let pictures: EditorPictures
    let imageURL: (String) -> URL?
    /// Of the text, without margins.
    var width: CGFloat
    /// The caret is in this line, so its Markdown shows. Everywhere else only what it means does.
    var isOpen = false
    /// The first line names the note, whether or not it is written as a heading.
    var titlesFirstLine = false
    /// A tick is being drawn over the box of this line.
    var isSettling = false
    var matches: [Range<Int>] = []
    var currentMatch: Range<Int>?
    /// Of the table the line belongs to. `nil` when it is too wide for columns.
    var columns: TableLayout.Columns?

    /// A first line longer than this is a paragraph and not a name.
    static let longestTitle = 80

    /// - Parameter text: the stored text of the line, with its line break.
    func style(_ text: NSMutableAttributedString, line index: Int, of document: MarkdownDocument) {
        let line = shown(document.lines[index], at: index)
        let units = document.units
        let whole = NSRange(location: 0, length: text.length)
        let style = LineStyle.make(for: index, in: document)
        let metrics = LineMetrics.make(for: line, in: units, fontSize: theme.fontSize) { theme.width(of: units, $0, in: line) }
        var decoration = decoration(for: line, metrics: metrics)
        let image = LineStyle.image(of: style.links, in: units)
        decoration.picture = image.flatMap { picture(at: $0.path, x: metrics.hang) }
        decoration.rule = rule(below: index, of: document)

        text.addAttributes(theme.base, range: whole)
        text.addAttributes([.font: theme.font(for: line), .foregroundColor: theme.lineColor(line)], range: whole)
        let spaceBelow = decoration.picture.map { $0.size.height + EditorTheme.pictureGap * 2 } ?? 0
        let isOnlyImage = document.lines[index].kind == .paragraph && line.quoteDepth == 0 && image?.range == units.trimmingBlanks(line.content)
        let height = isOpen ? nil : restingHeight(of: line, isOnlyImage: isOnlyImage)
        text.addAttribute(.paragraphStyle, value: theme.paragraphStyle(
            for: line, metrics: metrics, isFirst: index == 0, height: height, spaceBelow: spaceBelow
        ), range: whole)
        if height != nil, line.breakLength > 0, line.end == units.count {
            // The empty last line takes its height from this break too, and somebody is about to write there.
            text.addAttribute(.paragraphStyle, value: theme.paragraphStyle(
                for: line, metrics: metrics, isFirst: index == 0, spaceBelow: spaceBelow
            ), range: NSRange(location: line.textLength, length: line.breakLength))
        }
        if line.headingLevel != nil, line.breakLength > 0 {
            // An empty last line takes its height from this break, and it is no heading.
            text.addAttribute(.font, value: theme.body, range: NSRange(location: line.textLength, length: line.breakLength))
        }
        // The pipes of a table without columns are all that keeps its cells apart.
        let keepsMarks = isOpen || line.isTable && line.kind != .tableDelimiter && columns == nil
        for run in style.runs {
            text.addAttributes(theme.attributes(for: run.style, in: line, isOpen: keepsMarks), range: local(run.range, in: line))
        }
        if let image, !isOpen {
            text.addAttributes(theme.attributes(for: .syntax, in: line, isOpen: false), range: local(image.range, in: line))
        }
        if line.kind == .divider, !isOpen {
            // Unlike other marks it keeps its height, which is the air around the line.
            text.addAttributes([.foregroundColor: NSColor.clear, .font: theme.body], range: NSRange(location: 0, length: line.textLength))
        }
        for stretch in metrics.stretches where !stretch.range.isEmpty {
            let missing = stretch.width - theme.width(of: units, stretch.range, in: line)
            text.addAttribute(.kern, value: missing / CGFloat(stretch.range.count), range: local(stretch.range, in: line))
        }
        if let columns, isOpen || line.kind != .tableDelimiter {
            align(text, line: index, of: document, runs: style.runs, columns: columns)
        }

        // A little air at the sides, which the marks give while they show. At rest they still take that room, or the
        // surface would touch the word before it. The columns of a table count without it.
        let isSpaced = !isOpen && !line.isTable
        decoration.pillPadding = isOpen ? 1 : isSpaced ? 0 : EditorTheme.pillPadding
        decoration.pills = style.codeSpans.map { relative($0, to: line) }
        for pill in decoration.pills where isSpaced && pill.count > 1 {
            for mark in [pill.lowerBound, pill.upperBound - 1] {
                text.addAttribute(.kern, value: EditorTheme.pillPadding, range: NSRange(location: mark, length: 1))
            }
        }
        decoration.matches = matches.filter { $0 != currentMatch }.map { relative($0.clamped(to: line.start..<line.textEnd), to: line) }
        decoration.currentMatch = currentMatch.map { relative($0.clamped(to: line.start..<line.textEnd), to: line) }
        decoration.capHeight = theme.font(for: line).capHeight
        decoration.descent = -theme.font(for: line).descender
        if !decoration.isEmpty { text.addAttribute(.editorDecoration, value: DecorationBox(decoration), range: whole) }
    }

    /// The first line of a note is its title before anyone writes a `#`.
    private func shown(_ line: MarkdownLine, at index: Int) -> MarkdownLine {
        guard titlesFirstLine, index == 0, line.kind == .paragraph, line.quoteDepth == 0, line.textLength <= Self.longestTitle else { return line }
        var line = line
        line.kind = .heading(1)
        return line
    }

    /// Lines whose characters are only instructions become the space around what they draw.
    private func restingHeight(of line: MarkdownLine, isOnlyImage: Bool) -> CGFloat? {
        switch line.kind {
        case .fenceOpen, .fenceClose: EditorTheme.codeEdge
        case .tableDelimiter: 1
        default: isOnlyImage ? 1 : nil
        }
    }

    /// Pipes give way to hairlines under the rows, and under the head a stronger one.
    private func rule(below index: Int, of document: MarkdownDocument) -> Decoration.Rule? {
        switch document.lines[index].kind {
        case .tableHeader: .head
        case .tableRow: index + 1 < document.lines.count && document.lines[index + 1].kind == .tableRow ? .row : nil
        default: nil
        }
    }

    private func align(
        _ text: NSMutableAttributedString, line index: Int, of document: MarkdownDocument, runs: [StyleRun], columns: TableLayout.Columns
    ) {
        let line = document.lines[index]
        let units = document.units
        let paddings = TableLayout.paddings(ofLine: index, in: document, columns: columns) {
            theme.width(ofCell: $0, of: units, runs: runs, in: line, isOpen: isOpen)
        }
        for padding in paddings {
            text.addAttribute(.kern, value: padding.width, range: NSRange(location: padding.position - line.start, length: 1))
        }
        guard !isOpen else { return }
        // Out of sight they keep their width, so nothing moves when the caret comes to the row.
        for pipe in TableRow.pipes(in: units, line.content) {
            text.addAttribute(.font, value: theme.font(for: line), range: local(pipe..<pipe + 1, in: line))
        }
    }

    private func decoration(for line: MarkdownLine, metrics: LineMetrics) -> Decoration {
        var decoration = Decoration()
        decoration.quoteBars = metrics.quoteBars
        if !metrics.quoteBars.isEmpty { decoration.quoteDrop = (EditorTheme.lineSpacing(theme.fontSize) / 2).rounded(.down) }
        decoration.isDivider = line.kind == .divider && !isOpen
        if let item = line.item {
            if let isDone = item.isDone {
                decoration.box = Decoration.Box(x: metrics.box, isDone: isDone && !isSettling)
            } else if item.number == nil {
                decoration.bullet = Decoration.Bullet(x: metrics.marker, isNested: line.indent > 0)
            }
        }
        switch line.kind {
        case .fenceOpen: decoration.card = .top
        case .code: decoration.card = .middle
        case .fenceClose: decoration.card = .bottom
        default: break
        }
        decoration.cardX = metrics.hang
        return decoration
    }

    private func picture(at path: String, x: CGFloat) -> Decoration.Picture? {
        switch pictures.state(of: path, at: imageURL(path)) {
        case .loaded(let image, let size): Decoration.Picture(image: image, size: PictureSize.fit(size, width: width - x), x: x)
        case .missing: Decoration.Picture(image: nil, size: PictureSize.missing, x: x)
        // Files take milliseconds. A placeholder would only flash.
        case .loading: nil
        }
    }

    private func local(_ range: Range<Int>, in line: MarkdownLine) -> NSRange { relative(range, to: line).nsRange }
    private func relative(_ range: Range<Int>, to line: MarkdownLine) -> Range<Int> { range.lowerBound - line.start..<range.upperBound - line.start }
}
