import AppKit
import NocthlyDesign

/// A line of the note with its decorations: quote bars, check boxes, code surfaces, dividers and pictures.
nonisolated final class EditorFragment: NSTextLayoutFragment {
    private let decoration: Decoration

    init(textElement: NSTextElement, range: NSTextRange?, decoration: Decoration) {
        self.decoration = decoration
        super.init(textElement: textElement, range: range)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    /// The tick of a task, in the coordinates of the text container.
    var boxFrame: CGRect? {
        guard let box = decoration.box, let middle = middle(of: textLineFragments.first) else { return nil }
        let frame = layoutFragmentFrame
        return CGRect(x: box.x, y: frame.minY + middle - Self.boxSide / 2, width: Self.boxSide, height: Self.boxSide)
    }

    /// Where the hairline under a row goes, from the top of the fragment. It counts from the letters: the space of the
    /// row is above them, and what is below belongs to the next one.
    var ruleTop: CGFloat? {
        let lines = textLineFragments
        guard decoration.rule != nil, let last = lines.last(where: { $0.characterRange.length > 0 }) else { return nil }
        return last.typographicBounds.minY + last.glyphOrigin.y + decoration.descent + EditorTheme.rowSpacing / 2
    }

    // MARK: - Space

    /// The space of a picture is the paragraph's own space below, except in the last line of the note, which has none. A
    /// line break at the end makes another line after this one.
    override var bottomMargin: CGFloat {
        guard let picture = decoration.picture, isLast, !endsInBreak else { return super.bottomMargin }
        return picture.size.height + EditorTheme.pictureGap * 2
    }

    override var renderingSurfaceBounds: CGRect {
        guard !decoration.isEmpty else { return super.renderingSurfaceBounds }
        let frame = layoutFragmentFrame
        let below = max(
            decoration.picture.map { $0.size.height + EditorTheme.pictureGap * 2 } ?? 0, decoration.quoteDrop,
            decoration.rule == nil ? 0 : EditorTheme.rowSpacing
        )
        return super.renderingSurfaceBounds.union(CGRect(x: -frame.minX, y: 0, width: containerWidth, height: frame.height + below))
    }

    private var containerWidth: CGFloat { textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.maxX }

    private var isLast: Bool {
        guard let end = textElement?.elementRange?.endLocation, let last = textLayoutManager?.documentRange.endLocation else { return true }
        return end.compare(last) == .orderedSame
    }

    private var endsInBreak: Bool { (textElement as? NSTextParagraph)?.attributedString.string.last?.isNewline == true }

    /// Without the empty last line of the note, which belongs to the fragment above it but not to its block.
    private var textHeight: CGFloat {
        let lines = textLineFragments
        guard let last = lines.last, last.characterRange.length == 0, lines.count > 1 else { return layoutFragmentFrame.height }
        // Since macOS 15 the empty line can say that it is higher than the text before it.
        return max(last.typographicBounds.minY, lines[lines.count - 2].typographicBounds.maxY)
    }

    /// The middle of the capital letters of a line.
    private func middle(of line: NSTextLineFragment?) -> CGFloat? {
        line.map { $0.typographicBounds.minY + $0.glyphOrigin.y - decoration.capHeight / 2 }
    }

    // MARK: - Drawing

    static let boxSide: CGFloat = 15

    override func draw(at point: CGPoint, in context: CGContext) {
        guard !decoration.isEmpty else { return super.draw(at: point, in: context) }
        let origin = CGPoint(x: point.x - layoutFragmentFrame.minX, y: point.y)
        context.saveGState()
        drawCard(at: origin, in: context)
        drawQuoteBars(at: origin, in: context)
        fill(decoration.pills, NTheme.Palette.surfaceActive, padding: decoration.pillPadding, at: origin, in: context)
        fill(decoration.matches, Self.match, at: origin, in: context)
        fill(decoration.currentMatch.map { [$0] } ?? [], Self.currentMatch, at: origin, in: context)
        drawRule(at: origin, in: context)
        context.restoreGState()
        super.draw(at: point, in: context)
        context.saveGState()
        if let middle = middle(of: textLineFragments.first) { drawMarkers(at: CGPoint(x: origin.x, y: origin.y + middle), in: context) }
        drawPicture(at: origin, in: context)
        context.restoreGState()
    }

    private static let match = NTheme.Palette.accent.withOpacity(0.32)
    private static let currentMatch = NTheme.Palette.accent.withOpacity(0.85)

    private func drawCard(at origin: CGPoint, in context: CGContext) {
        guard let card = decoration.card else { return }
        let frame = CGRect(x: origin.x + decoration.cardX, y: origin.y, width: containerWidth - decoration.cardX, height: textHeight)
        guard frame.width > 0, frame.height > 0 else { return }
        // Rounded only at the ends of the block: the other corners go past the line and are cut off.
        let radius = min(NTheme.Radius.control, frame.height, frame.width / 2)
        var shape = frame
        if card != .top { shape = shape.union(shape.offsetBy(dx: 0, dy: -radius * 2)) }
        if card != .bottom { shape = shape.union(shape.offsetBy(dx: 0, dy: radius * 2)) }
        context.saveGState()
        context.clip(to: frame)
        context.setFillColor(NTheme.Palette.surface.nsColor.cgColor)
        context.addPath(CGPath(roundedRect: shape, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
        context.restoreGState()
    }

    private func drawQuoteBars(at origin: CGPoint, in context: CGContext) {
        guard !decoration.quoteBars.isEmpty else { return }
        context.setFillColor(NTheme.Palette.textPrimary.withOpacity(0.28).nsColor.cgColor)
        for x in decoration.quoteBars {
            context.fill(CGRect(x: origin.x + x, y: origin.y + decoration.quoteDrop, width: 2, height: textHeight))
        }
    }

    private func drawRule(at origin: CGPoint, in context: CGContext) {
        guard let rule = decoration.rule, let ruleTop else { return }
        context.setFillColor(NTheme.Palette.textPrimary.withOpacity(rule == .head ? 0.26 : 0.12).nsColor.cgColor)
        context.fill(CGRect(x: origin.x, y: (origin.y + ruleTop).rounded(), width: containerWidth, height: NTheme.hairline * 2))
    }

    /// Rounded surfaces behind parts of the text.
    private func fill(_ parts: [Range<Int>], _ color: NColorValue, padding: CGFloat = 1, at origin: CGPoint, in context: CGContext) {
        guard !parts.isEmpty, let layout = textLayoutManager, let start = textElement?.elementRange?.location else { return }
        context.setFillColor(color.nsColor.cgColor)
        let top = layoutFragmentFrame.minY
        for part in parts {
            guard let lower = layout.location(start, offsetBy: part.lowerBound), let upper = layout.location(start, offsetBy: part.upperBound),
                  let range = NSTextRange(location: lower, end: upper) else { continue }
            layout.enumerateTextSegments(in: range, type: .standard, options: []) { _, segment, baseline, _ in
                // The segment is as tall as the line with its spacing. The surface follows the letters.
                let capHeight = self.decoration.capHeight
                let height = capHeight * 1.9
                let frame = CGRect(
                    x: origin.x + segment.minX - padding, y: origin.y + segment.minY - top + baseline - capHeight / 2 - height / 2,
                    width: segment.width + padding * 2, height: height
                )
                let radius = min(4, frame.width / 2, frame.height / 2)
                context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.fillPath()
                return true
            }
        }
    }

    /// - Parameter origin: the left edge of the text, at the middle of the letters of the first line.
    private func drawMarkers(at origin: CGPoint, in context: CGContext) {
        if decoration.isDivider {
            context.setFillColor(NTheme.Palette.line.nsColor.cgColor)
            context.fill(CGRect(x: origin.x, y: origin.y.rounded(), width: containerWidth, height: NTheme.hairline * 2))
        }
        if let bullet = decoration.bullet {
            let frame = CGRect(x: origin.x + bullet.x + 4, y: origin.y - 2.5, width: 5, height: 5)
            if bullet.isNested {
                context.setStrokeColor(EditorTheme.quiet.cgColor)
                context.setLineWidth(1)
                context.strokeEllipse(in: frame.insetBy(dx: 0.5, dy: 0.5))
            } else {
                context.setFillColor(EditorTheme.quiet.cgColor)
                context.fillEllipse(in: frame)
            }
        }
        if let box = decoration.box {
            let side = Self.boxSide
            drawBox(CGRect(x: origin.x + box.x, y: origin.y - side / 2, width: side, height: side), isDone: box.isDone, in: context)
        }
    }

    /// A ring to fill, and then a tick on a full disc.
    private func drawBox(_ frame: CGRect, isDone: Bool, in context: CGContext) {
        guard isDone else {
            context.setStrokeColor(NTheme.Palette.textPrimary.withOpacity(0.45).nsColor.cgColor)
            context.setLineWidth(1.25)
            context.strokeEllipse(in: frame.insetBy(dx: 0.625, dy: 0.625))
            return
        }
        context.setFillColor(Self.doneColor.nsColor.cgColor)
        context.fillEllipse(in: frame)
        context.setStrokeColor(NTheme.Palette.panel.nsColor.cgColor)
        context.setLineWidth(1.5)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let tick = frame.insetBy(dx: Self.tickInset, dy: Self.tickInset)
        context.move(to: CGPoint(x: tick.minX + tick.width * 0.16, y: tick.minY + tick.height * 0.54))
        context.addLine(to: CGPoint(x: tick.minX + tick.width * 0.4, y: tick.minY + tick.height * 0.77))
        context.addLine(to: CGPoint(x: tick.minX + tick.width * 0.86, y: tick.minY + tick.height * 0.25))
        context.strokePath()
    }

    /// What is done steps back, so the tasks that are left stand out.
    static let doneColor = NTheme.Palette.textSecondary
    /// From the disc to the tick, which has the proportions of `NCheckmark`.
    static let tickInset: CGFloat = 3

    private func drawPicture(at origin: CGPoint, in context: CGContext) {
        guard let picture = decoration.picture, picture.size.height > 0 else { return }
        let lines = textLineFragments
        guard let last = lines.last(where: { $0.characterRange.length > 0 }) ?? lines.last else { return }
        var top = last.typographicBounds.maxY + EditorTheme.pictureGap
        // When the note ends right after this line, the empty last line belongs to this fragment. The space for the
        // picture is before it, or else the picture goes below.
        if let extra = lines.last, extra.characterRange.length == 0, extra.typographicBounds.minY - top < picture.size.height {
            top = max(top, extra.typographicBounds.maxY + EditorTheme.pictureGap)
        }
        let frame = CGRect(origin: CGPoint(x: origin.x + picture.x, y: origin.y + top), size: picture.size)
        let radius = min(NTheme.Radius.control, frame.height / 2, frame.width / 2)
        context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        guard let image = picture.image else {
            context.setFillColor(NTheme.Palette.surface.nsColor.cgColor)
            context.fillPath()
            drawMissingPicture(in: frame, context)
            return
        }
        context.clip()
        // Images are drawn upwards and the text goes down.
        context.translateBy(x: frame.minX, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: frame.size))
    }

    /// Two hills and a sun, as in the usual symbol for a photo.
    private func drawMissingPicture(in frame: CGRect, _ context: CGContext) {
        let icon = CGRect(x: frame.midX - 12, y: frame.midY - 9, width: 24, height: 18)
        context.setStrokeColor(NTheme.Palette.textTertiary.nsColor.cgColor)
        context.setLineWidth(1.5)
        context.setLineJoin(.round)
        context.addPath(CGPath(roundedRect: icon, cornerWidth: 3, cornerHeight: 3, transform: nil))
        context.strokePath()
        context.move(to: CGPoint(x: icon.minX + 3, y: icon.maxY - 4))
        context.addLine(to: CGPoint(x: icon.minX + 9, y: icon.minY + 8))
        context.addLine(to: CGPoint(x: icon.minX + 14, y: icon.maxY - 5))
        context.addLine(to: CGPoint(x: icon.minX + 17, y: icon.maxY - 8))
        context.addLine(to: CGPoint(x: icon.maxX - 3, y: icon.maxY - 4))
        context.strokePath()
        context.strokeEllipse(in: CGRect(x: icon.maxX - 8, y: icon.minY + 3, width: 3.5, height: 3.5))
    }
}
