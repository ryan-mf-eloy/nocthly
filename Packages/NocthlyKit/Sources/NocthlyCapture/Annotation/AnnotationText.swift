import CoreGraphics
import CoreText
import Foundation

/// Lays text out the same way for measuring and for drawing.
struct AnnotationText {
    private var lines: [(line: CTLine, width: CGFloat)]
    private var ascent: CGFloat
    private var capHeight: CGFloat
    private var lineHeight: CGFloat
    private var inset: CGFloat

    /// Includes the space around the text when it sits on a label.
    var size: CGSize {
        CGSize(
            width: (lines.map(\.width).max() ?? 0).rounded(.up) + inset * 2,
            height: (lineHeight * CGFloat(lines.count)).rounded(.up) + inset * 2
        )
    }

    init(_ text: String, fontSize: CGFloat, color: AnnotationColor, inset: CGFloat) {
        let font = Self.font(size: fontSize)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { part in
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: String(part), attributes: attributes) as CFAttributedString
            )
            return (line, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        }
        ascent = CTFontGetAscent(font)
        capHeight = CTFontGetCapHeight(font)
        lineHeight = ascent + CTFontGetDescent(font) + CTFontGetLeading(font)
        self.inset = inset
    }

    /// Draws from the top left corner `origin` into a context whose y axis points down.
    func draw(at origin: CGPoint, in context: CGContext) {
        for (index, item) in lines.enumerated() {
            let baseline = origin.y + inset + ascent + CGFloat(index) * lineHeight
            draw(item.line, from: CGPoint(x: origin.x + inset, y: baseline), in: context)
        }
    }

    /// Draws a single line whose capital letters and digits are centred on `center`.
    func draw(centeredAt center: CGPoint, in context: CGContext) {
        guard let item = lines.first else { return }
        draw(item.line, from: CGPoint(x: center.x - item.width / 2, y: center.y + capHeight / 2), in: context)
    }

    private func draw(_ line: CTLine, from baseline: CGPoint, in context: CGContext) {
        // The text matrix is not part of the state that `saveGState` keeps.
        let previous = context.textMatrix
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = baseline
        CTLineDraw(line, context)
        context.textMatrix = previous
    }

    static func font(size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }
}

extension AnnotationColor {
    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}
