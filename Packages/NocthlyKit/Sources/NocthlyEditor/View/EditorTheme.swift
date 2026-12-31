import AppKit
import NocthlyDesign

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
    private let digitWidth: CGFloat
    private var fonts: [FontKey: NSFont] = [:]

    private struct FontKey: Hashable {
        var size: CGFloat
        var isMono: Bool
        var isBold: Bool
        var isItalic: Bool
    }

    init(fontSize: CGFloat) {
        self.fontSize = fontSize
        body = .systemFont(ofSize: fontSize)
        mono = .monospacedSystemFont(ofSize: (fontSize * 0.87).rounded(), weight: .regular)
        digitWidth = ("0" as NSString).size(withAttributes: [.font: mono]).width
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = Self.lineSpacing(fontSize)
        base = [.font: body, .foregroundColor: Self.text, .paragraphStyle: paragraph]
    }

    // MARK: - Colours

    nonisolated static let text = NTheme.Palette.textPrimary.withOpacity(0.92).nsColor
    nonisolated static let strong = NTheme.Palette.textPrimary.nsColor
    nonisolated static let dimmed = NTheme.Palette.textTertiary.nsColor
    nonisolated static let quiet = NTheme.Palette.textSecondary.nsColor
    nonisolated static let link = NTheme.Palette.accentText.nsColor
    nonisolated static let accent = NTheme.Palette.accent.nsColor
    nonisolated static let selection = NColorValue(red: 0.55, green: 0.49, blue: 1, opacity: 0.45).nsColor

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

    private nonisolated static func lineSpacing(_ fontSize: CGFloat) -> CGFloat { (fontSize * 0.3).rounded() }

    private nonisolated static func headingScale(_ level: Int) -> CGFloat {
        switch level {
        case 1: 1.6
        case 2: 1.33
        case 3: 1.13
        default: 1
        }
    }

    /// Width in the font of tables, where nearly every character is as wide as a digit.
    func monoWidth(of units: [UInt16], _ range: Range<Int>) -> CGFloat {
        if units[range].allSatisfy({ $0 >= Unit.space && $0 < 0x7F }) { return CGFloat(range.count) * digitWidth }
        return (units.string(range) as NSString).size(withAttributes: [.font: mono]).width
    }

    /// Width in the font of a line, without its bold and italic parts.
    func width(of units: [UInt16], _ range: Range<Int>, in line: MarkdownLine) -> CGFloat {
        (units.string(range) as NSString).size(withAttributes: [.font: font(for: line)]).width
    }

    // MARK: - Attributes

    func paragraphStyle(for line: MarkdownLine, metrics: LineMetrics, isFirst: Bool, spaceBelow: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = line.isCode ? 2 : Self.lineSpacing(fontSize)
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
        if let level = line.headingLevel, !isFirst { style.paragraphSpacingBefore = (fontSize * (level == 1 ? 0.8 : 0.5)).rounded() }
        return style
    }

    /// The font of a line before its bold and italic parts.
    func font(for line: MarkdownLine) -> NSFont { font(for: [], in: line) }

    func font(for style: TextStyle, in line: MarkdownLine) -> NSFont {
        let level = line.headingLevel
        let isMono = line.isCode || line.isTable || style.contains(.code)
        let size = (isMono ? mono.pointSize : fontSize) * (level.map(Self.headingScale) ?? 1)
        let isBold = level != nil || line.kind == .tableHeader || style.contains(.bold)
        let key = FontKey(size: size.rounded(), isMono: isMono, isBold: isBold, isItalic: style.contains(.italic))
        if let font = fonts[key] { return font }
        let weight: NSFont.Weight = isBold ? .semibold : .regular
        var font = isMono ? NSFont.monospacedSystemFont(ofSize: key.size, weight: weight) : .systemFont(ofSize: key.size, weight: weight)
        if key.isItalic {
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            font = NSFont(descriptor: descriptor, size: key.size) ?? font
        }
        fonts[key] = font
        return font
    }

    func attributes(for style: TextStyle, in line: MarkdownLine) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [:]
        if !style.isDisjoint(with: [.bold, .italic, .code]) { attributes[.font] = font(for: style, in: line) }
        if let color = Self.color(for: style) { attributes[.foregroundColor] = color }
        if style.contains(.strikethrough) || style.contains(.done) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = Self.dimmed
        }
        return attributes
    }

    func lineColor(_ line: MarkdownLine) -> NSColor {
        if line.isCode { return Self.codeText }
        return line.headingLevel != nil ? Self.strong : line.quoteDepth > 0 ? Self.quiet : Self.text
    }

    private nonisolated static func color(for style: TextStyle) -> NSColor? {
        let colors: [(TextStyle, NSColor)] = [
            (.hidden, .clear), (.syntax, dimmed), (.done, dimmed), (.link, link), (.number, quiet), (.codeKeyword, codeKeyword),
            (.codeString, codeString), (.codeComment, codeComment), (.codeNumber, codeNumber), (.codeType, codeType), (.bold, strong),
        ]
        return colors.first { style.contains($0.0) }?.1
    }
}
