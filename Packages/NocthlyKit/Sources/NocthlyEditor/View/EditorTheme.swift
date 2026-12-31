import AppKit
import NocthlyDesign
import SwiftUI

extension NColorValue {
    nonisolated var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: opacity) }
}

/// Fonts, colours and distances of the text at one size.
final class EditorTheme {
    let fontSize: CGFloat
    let body: NSFont
    let mono: NSFont
    /// What the text storage holds for every character. The Markdown styles only exist on screen.
    let base: [NSAttributedString.Key: Any]
    /// For Markdown that is not being edited. The characters stay in the line and take no room in it.
    private let vanished: NSFont
    private let digitWidth: CGFloat
    private var fonts: [FontKey: NSFont] = [:]
    private var cellWidths: [CellKey: CGFloat] = [:]

    private struct CellKey: Hashable {
        var text: String
        var isHeader: Bool
    }

    private struct FontKey: Hashable {
        var size: CGFloat
        var isMono: Bool
        var weight: NTypeface.Weight
        var isItalic: Bool
    }

    init(fontSize: CGFloat) {
        self.fontSize = fontSize
        body = NTypeface.platformFont(fontSize)
        mono = NTypeface.platformMono((fontSize * 0.87).rounded())
        vanished = NTypeface.platformFont(0.1)
        digitWidth = ("0" as NSString).size(withAttributes: [.font: mono]).width
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Self.lineSpacing(fontSize)
        base = [.font: body, .foregroundColor: Self.text, .paragraphStyle: paragraph]
    }

    // MARK: - Colours

    nonisolated static let text = NTheme.Palette.textPrimary.withOpacity(0.92).nsColor
    nonisolated static let strong = NTheme.Palette.textPrimary.nsColor
    nonisolated static let dimmed = NTheme.Palette.textTertiary.platformColor(increased: NTheme.IncreasedContrast.textTertiary)
    nonisolated static let quiet = NTheme.Palette.textSecondary.platformColor(increased: NTheme.IncreasedContrast.textSecondary)
    nonisolated static let link = NTheme.Palette.accentText.nsColor
    nonisolated static let caret = NTheme.Palette.textPrimary.nsColor
    nonisolated static let selection = NTheme.Palette.textPrimary.withOpacity(0.24).nsColor

    // The same colours as code in the assistant's answers.
    private nonisolated static let codeText = NColorValue(white: 1, opacity: 0.88).nsColor
    private nonisolated static let codeKeyword = NColorValue(red: 0.76, green: 0.68, blue: 1).nsColor
    private nonisolated static let codeString = NColorValue(red: 0.55, green: 0.86, blue: 0.68).nsColor
    private nonisolated static let codeComment = NColorValue(white: 1, opacity: 0.5).nsColor
    private nonisolated static let codeNumber = NColorValue(red: 0.98, green: 0.78, blue: 0.47).nsColor
    private nonisolated static let codeType = NColorValue(red: 0.52, green: 0.80, blue: 0.96).nsColor

    // MARK: - Distances

    nonisolated static let codePadding: CGFloat = 12
    nonisolated static let pictureGap: CGFloat = 8
    /// Air between the columns of a table.
    nonisolated static let columnGap: CGFloat = 12
    /// Between two rows, half before the hairline and half after it.
    nonisolated static let rowSpacing: CGFloat = 12
    /// The first and the last line of a block of code at rest are only the edges of its surface.
    nonisolated static let codeEdge: CGFloat = 10
    /// Between inline code and the edges of its surface.
    nonisolated static let pillPadding: CGFloat = 3

    nonisolated static func lineSpacing(_ fontSize: CGFloat) -> CGFloat { (fontSize * 0.3).rounded() }

    /// Weight and the space around them tell headings apart more than size does.
    private nonisolated static func headingScale(_ level: Int) -> CGFloat {
        switch level {
        case 1: 1.4
        case 2: 1.14
        default: 1
        }
    }

    /// The font of a title, for the words that wait where it goes.
    static func titleHint(_ fontSize: CGFloat) -> Font { NTypeface.font((fontSize * headingScale(1)).rounded(), .medium) }

    /// The same for the caret of a line that has nothing written yet.
    func titleFont() -> NSFont { font(for: MarkdownLine(kind: .heading(1))) }

    /// The width of a cell of a table, with its bold and its code.
    func width(ofCell range: Range<Int>, of units: [UInt16], runs: [StyleRun], in line: MarkdownLine, isOpen: Bool) -> CGFloat {
        let text = units.string(range)
        guard runs.contains(where: { $0.range.overlaps(range) }) else {
            let key = CellKey(text: text, isHeader: line.kind == .tableHeader)
            if let width = cellWidths[key] { return width }
            let width = (text as NSString).size(withAttributes: [.font: font(for: line)]).width
            // Enough for a very long table, and forgotten before it becomes a second copy of the notes.
            if cellWidths.count > 4_000 { cellWidths = [:] }
            cellWidths[key] = width
            return width
        }
        let styled = NSMutableAttributedString(string: text, attributes: [.font: font(for: line)])
        for run in runs where run.range.overlaps(range) {
            guard let font = attributes(for: run.style, in: line, isOpen: isOpen)[.font] else { continue }
            let part = run.range.clamped(to: range)
            styled.addAttribute(.font, value: font, range: NSRange(location: part.lowerBound - range.lowerBound, length: part.count))
        }
        return styled.size().width
    }

    /// Width in the font of a line, without its bold and italic parts.
    func width(of units: [UInt16], _ range: Range<Int>, in line: MarkdownLine) -> CGFloat {
        (units.string(range) as NSString).size(withAttributes: [.font: font(for: line)]).width
    }

    // MARK: - Attributes

    /// - Parameters:
    ///   - height: of the line itself, when its characters are not shown.
    ///   - spaceBelow: for a picture.
    func paragraphStyle(
        for line: MarkdownLine, metrics: LineMetrics, isFirst: Bool, height: CGFloat? = nil, spaceBelow: CGFloat
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = line.isCode ? 2 : line.isTable ? Self.rowSpacing : Self.lineSpacing(fontSize)
        style.headIndent = metrics.hang
        style.paragraphSpacing = spaceBelow
        style.tabStops = []
        style.defaultTabInterval = line.isCode ? digitWidth * 4 : LineMetrics.column(fontSize) * 4
        // Markers, bars, surfaces and columns are placed from the left, so their text starts there in every language.
        if line.isCode || line.isTable || line.item != nil || line.quoteDepth > 0 { style.baseWritingDirection = .leftToRight }
        if line.isCode {
            style.firstLineHeadIndent = Self.codePadding
            style.headIndent = metrics.hang + Self.codePadding
            style.tailIndent = -Self.codePadding
        }
        if let level = line.headingLevel {
            if !isFirst { style.paragraphSpacingBefore = (fontSize * (level == 1 ? 1.1 : level == 2 ? 0.9 : 0.6)).rounded() }
            if level == 1 { style.paragraphSpacing = max(spaceBelow, (fontSize * 0.3).rounded()) }
        }
        if let height {
            style.lineSpacing = 0
            style.minimumLineHeight = height
            style.maximumLineHeight = height
        }
        return style
    }

    /// The font of a line before its bold and italic parts.
    func font(for line: MarkdownLine) -> NSFont { font(for: [], in: line) }

    func font(for style: TextStyle, in line: MarkdownLine) -> NSFont {
        let level = line.headingLevel
        let isMono = line.isCode || style.contains(.code)
        let size = (isMono ? mono.pointSize : fontSize) * (level.map(Self.headingScale) ?? 1)
        let weight: NTypeface.Weight = style.contains(.bold) || (level ?? 0) > 2 ? .semibold
            : level != nil || line.kind == .tableHeader ? .medium : .regular
        let key = FontKey(size: size.rounded(), isMono: isMono, weight: weight, isItalic: style.contains(.italic))
        if let font = fonts[key] { return font }
        let font = isMono
            ? NTypeface.platformMono(key.size, weight) : NTypeface.platformFont(key.size, weight, italic: key.isItalic)
        fonts[key] = font
        return font
    }

    /// - Parameter isOpen: the line is being edited, so its Markdown shows.
    func attributes(for style: TextStyle, in line: MarkdownLine, isOpen: Bool) -> [NSAttributedString.Key: Any] {
        if style.contains(.syntax), !isOpen { return [.font: vanished, .foregroundColor: NSColor.clear] }
        var attributes: [NSAttributedString.Key: Any] = [:]
        if style.contains(.syntax), line.headingLevel != nil {
            // Smaller than the heading, which then moves less when they come and go.
            attributes[.font] = body
        } else if !style.isDisjoint(with: [.bold, .italic, .code]) {
            attributes[.font] = font(for: style, in: line)
        }
        if let color = Self.color(for: style) { attributes[.foregroundColor] = color }
        if style.contains(.strikethrough) || style.contains(.done) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = Self.dimmed
        }
        return attributes
    }

    func lineColor(_ line: MarkdownLine) -> NSColor {
        if line.isCode { return Self.codeText }
        return line.headingLevel != nil ? Self.strong : line.quoteDepth > 0 || line.kind == .tableHeader ? Self.quiet : Self.text
    }

    private nonisolated static func color(for style: TextStyle) -> NSColor? {
        let colors: [(TextStyle, NSColor)] = [
            (.hidden, .clear), (.syntax, dimmed), (.done, dimmed), (.link, link), (.number, quiet), (.codeKeyword, codeKeyword),
            (.codeString, codeString), (.codeComment, codeComment), (.codeNumber, codeNumber), (.codeType, codeType), (.bold, strong),
        ]
        return colors.first { style.contains($0.0) }?.1
    }
}
