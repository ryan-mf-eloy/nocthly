import AppKit

/// Builds what the screen shows for one line of the note. The stored text stays plain, so undo and input methods
/// never see the styles.
struct ParagraphStyler {
    let theme: EditorTheme
    let pictures: EditorPictures
    let imageURL: (String) -> URL?
    /// Of the text, without margins.
    var width: CGFloat
    /// The line whose divider shows its characters, because the caret is there.
    var openDivider: Int?
    var matches: [Range<Int>] = []
    var currentMatch: Range<Int>?
    /// Extra space after characters, for the columns of a table.
    var paddings: [TableLayout.Padding] = []

    /// - Parameter text: the stored text of the line, with its line break.
    func style(_ text: NSMutableAttributedString, line index: Int, of document: MarkdownDocument) {
        let line = document.lines[index]
        let units = document.units
        let whole = NSRange(location: 0, length: text.length)
        let style = LineStyle.make(for: index, in: document)
        let metrics = LineMetrics.make(for: line, in: units, fontSize: theme.fontSize) { theme.width(of: units, $0, in: line) }
        var decoration = decoration(for: line, metrics: metrics, isDividerOpen: openDivider == index)
        decoration.picture = picture(of: style, in: units, at: metrics.hang)

        text.addAttributes(theme.base, range: whole)
        text.addAttributes([.font: theme.font(for: line), .foregroundColor: theme.lineColor(line)], range: whole)
        let spaceBelow = decoration.picture.map { $0.size.height + EditorTheme.pictureGap * 2 } ?? 0
        text.addAttribute(
            .paragraphStyle, value: theme.paragraphStyle(for: line, metrics: metrics, isFirst: index == 0, spaceBelow: spaceBelow), range: whole
        )
        if line.headingLevel != nil, line.breakLength > 0 {
            // An empty last line takes its height from this break, and it is no heading.
            text.addAttribute(.font, value: theme.body, range: NSRange(location: line.textLength, length: line.breakLength))
        }
        for run in style.runs {
            text.addAttributes(theme.attributes(for: run.style, in: line), range: local(run.range, in: line))
        }
        if decoration.isDivider {
            text.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: 0, length: line.textLength))
        }
        for stretch in metrics.stretches where !stretch.range.isEmpty {
            let missing = stretch.width - theme.width(of: units, stretch.range, in: line)
            text.addAttribute(.kern, value: missing / CGFloat(stretch.range.count), range: local(stretch.range, in: line))
        }
        for padding in paddings {
            text.addAttribute(.kern, value: padding.width, range: NSRange(location: padding.position - line.start, length: 1))
        }

        decoration.pills = style.codeSpans.map { relative($0, to: line) }
        decoration.matches = matches.filter { $0 != currentMatch }.map { relative($0.clamped(to: line.start..<line.textEnd), to: line) }
        decoration.currentMatch = currentMatch.map { relative($0.clamped(to: line.start..<line.textEnd), to: line) }
        decoration.capHeight = theme.font(for: line).capHeight
        if !decoration.isEmpty { text.addAttribute(.editorDecoration, value: DecorationBox(decoration), range: whole) }
    }

    private func decoration(for line: MarkdownLine, metrics: LineMetrics, isDividerOpen: Bool) -> Decoration {
        var decoration = Decoration()
        decoration.quoteBars = metrics.quoteBars
        decoration.isDivider = line.kind == .divider && !isDividerOpen
        if let item = line.item {
            if let isDone = item.isDone {
                decoration.box = Decoration.Box(x: metrics.box, isDone: isDone)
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

    private func picture(of style: LineStyle, in units: [UInt16], at x: CGFloat) -> Decoration.Picture? {
        guard let path = LineStyle.imagePath(of: style.links, in: units) else { return nil }
        return switch pictures.state(of: path, at: imageURL(path)) {
        case .loaded(let image, let size): Decoration.Picture(image: image, size: PictureSize.fit(size, width: width - x), x: x)
        case .missing: Decoration.Picture(image: nil, size: PictureSize.missing, x: x)
        // Files take milliseconds. A placeholder would only flash.
        case .loading: nil
        }
    }

    private func local(_ range: Range<Int>, in line: MarkdownLine) -> NSRange { relative(range, to: line).nsRange }
    private func relative(_ range: Range<Int>, to line: MarkdownLine) -> Range<Int> { range.lowerBound - line.start..<range.upperBound - line.start }
}
