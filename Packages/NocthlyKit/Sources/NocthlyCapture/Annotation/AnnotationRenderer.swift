import CoreGraphics
import Foundation
import NocthlyCore

/// Draws a document over its base image. The editor view and the export use the same code, so what is on
/// screen is what gets saved.
public final class AnnotationRenderer: Sendable {
    public let base: CapturedImage
    public var baseImage: CGImage { base.image }

    private struct RedactionKey: Hashable, Sendable {
        var id: UUID
        var area: CGRect
        var isSmooth: Bool
    }

    private let redactions = MutexBox<[RedactionKey: CGImage]>([:])

    public init(base: CapturedImage) {
        self.base = base
    }

    /// An empty document for this image.
    public func newDocument() -> AnnotationDocument {
        AnnotationDocument(baseSize: CGSize(width: baseImage.width, height: baseImage.height))
    }

    // MARK: Drawing

    /// Draws the base image and the annotations into `rect`.
    /// - Parameters:
    ///   - context: its y axis must point down, as in a SwiftUI `Canvas` or a flipped `NSView`.
    ///   - rect: where `visibleRect` lands, in the units of the context.
    ///   - visibleRect: part of the base image to show. Defaults to the crop; pass `document.baseRect` while
    ///     the crop is being edited.
    ///   - hiding: an annotation to leave out, such as text being typed in a field on top.
    public func draw(
        _ document: AnnotationDocument, in context: CGContext, rect: CGRect, visibleRect: CGRect? = nil, hiding: UUID? = nil
    ) {
        let visible = visibleRect ?? document.visibleRect
        guard visible.width > 0, visible.height > 0, rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: rect)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / visible.width, y: rect.height / visible.height)
        context.translateBy(x: -visible.minX, y: -visible.minY)
        context.interpolationQuality = .high
        Self.draw(baseImage, in: document.baseRect, of: context)
        for annotation in document.annotations where annotation.id != hiding {
            draw(annotation, in: context)
        }
    }

    /// The finished image at full resolution.
    public func image(for document: AnnotationDocument) throws -> CapturedImage {
        let size = document.outputSize
        guard let context = CGContext.bitmap(width: size.width, height: size.height, like: baseImage) else {
            throw CaptureError.imageEncodingFailed
        }
        context.translateBy(x: 0, y: CGFloat(size.height))
        context.scaleBy(x: 1, y: -1)
        draw(document, in: context, rect: CGRect(origin: .zero, size: size.cgSize))
        guard let image = context.makeImage() else { throw CaptureError.imageEncodingFailed }
        return CapturedImage(image: image, scale: base.scale)
    }

    /// The finished image as a file: what copy, save, drag and send use.
    public func data(
        for document: AnnotationDocument, as format: AppSettings.Capture.ImageFormat, quality: Double = 0.9
    ) throws -> Data {
        try image(for: document).data(as: format, quality: quality)
    }

    // MARK: Text

    public static func textSize(_ text: String, style: AnnotationStyle) -> CGSize {
        AnnotationText(text, fontSize: style.fontSize, color: style.color, inset: Annotation.textInset(for: style)).size
    }

    /// Gives every text annotation the frame its words really need. Call it after adding text or changing its
    /// style, so that selection and hit testing match the drawing.
    public static func fitText(in document: inout AnnotationDocument) {
        for annotation in document.annotations {
            guard case .text(let text, _) = annotation.shape else { continue }
            document.setTextSize(textSize(text, style: annotation.style), for: annotation.id)
        }
    }

    // MARK: Shapes

    private func draw(_ annotation: Annotation, in context: CGContext) {
        let style = annotation.style
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(style.color.cgColor)
        context.setStrokeColor(style.color.cgColor)
        context.setLineWidth(annotation.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.shape {
        case .arrow(let start, let end):
            let outline = ArrowGeometry.outline(from: start, to: end, lineWidth: style.lineWidth)
            guard !outline.isEmpty else { return }
            context.addLines(between: outline)
            context.closePath()
            context.fillPath()
        case .line(let start, let end):
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        case .rectangle(let rect):
            let area = rect.standardized
            guard area.width > 0, area.height > 0 else { return }
            let radius = min(style.lineWidth, area.width / 2, area.height / 2)
            context.addPath(CGPath(roundedRect: area, cornerWidth: radius, cornerHeight: radius, transform: nil))
            if style.isFilled { context.fillPath() } else { context.strokePath() }
        case .ellipse(let rect):
            if style.isFilled { context.fillEllipse(in: rect.standardized) } else { context.strokeEllipse(in: rect.standardized) }
        case .freehand(let points):
            strokeSmoothly(points, in: context)
        case .highlighter(let points):
            var color = style.color
            color.alpha *= 0.4
            context.setStrokeColor(color.cgColor)
            strokeSmoothly(points, in: context)
        case .text(let text, let frame):
            let inset = Annotation.textInset(for: style)
            let color = style.isFilled ? style.color.contrasting : style.color
            let layout = AnnotationText(text, fontSize: style.fontSize, color: color, inset: inset)
            if style.isFilled {
                let label = CGRect(origin: frame.origin, size: layout.size)
                let radius = min(style.fontSize * 0.3, label.width / 2, label.height / 2)
                context.addPath(CGPath(roundedRect: label, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.fillPath()
            }
            layout.draw(at: frame.origin, in: context)
        case .step(let number, let center):
            drawStep(number, center: center, radius: annotation.stepRadius, style: style, in: context)
        case .blur(let rect):
            drawRedaction(annotation.id, rect, isSmooth: true, in: context)
        case .pixelate(let rect):
            drawRedaction(annotation.id, rect, isSmooth: false, in: context)
        }
    }

    /// Curves through the midpoints of what the pointer reported, which removes the corners of fast strokes.
    private func strokeSmoothly(_ points: [CGPoint], in context: CGContext) {
        guard let first = points.first else { return }
        context.move(to: first)
        if points.count < 3 {
            // A line with no length and round caps draws a dot.
            context.addLine(to: points.last ?? first)
        } else {
            for index in 1..<points.count - 1 {
                let next = points[index + 1]
                let middle = CGPoint(x: (points[index].x + next.x) / 2, y: (points[index].y + next.y) / 2)
                context.addQuadCurve(to: middle, control: points[index])
            }
            context.addLine(to: points[points.count - 1])
        }
        context.strokePath()
    }

    private func drawStep(_ number: Int, center: CGPoint, radius: CGFloat, style: AnnotationStyle, in context: CGContext) {
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let contrast = style.color.contrasting
        context.setFillColor(contrast.cgColor)
        context.fillEllipse(in: circle)
        context.setFillColor(style.color.cgColor)
        context.fillEllipse(in: circle.insetBy(dx: radius * 0.1, dy: radius * 0.1))
        let digits = String(number)
        let fontSize = style.fontSize * (digits.count > 2 ? 0.7 : 1)
        AnnotationText(digits, fontSize: fontSize, color: contrast, inset: 0).draw(centeredAt: center, in: context)
    }

    // MARK: Blur and pixelate

    private func drawRedaction(_ id: UUID, _ rect: CGRect, isSmooth: Bool, in context: CGContext) {
        let whole = CGRect(x: 0, y: 0, width: baseImage.width, height: baseImage.height)
        // Rounded out so that no pixel on the edge is only partly covered.
        let area = rect.roundedOut.intersection(whole)
        guard area.width >= 1, area.height >= 1, let image = redaction(id, area, isSmooth: isSmooth) else { return }
        // Replaces instead of blending: with a translucent base, the original would show through.
        context.clip(to: area)
        context.setBlendMode(.copy)
        context.interpolationQuality = isSmooth ? .high : .none
        Self.draw(image, in: area, of: context)
    }

    private func redaction(_ id: UUID, _ area: CGRect, isSmooth: Bool) -> CGImage? {
        let key = RedactionKey(id: id, area: area, isSmooth: isSmooth)
        if let cached = redactions.withLock({ $0[key] }) { return cached }
        // The averages need no more than this, and a drag over a 5K capture asks for new ones at every step.
        guard let pixels = Self.pixels(of: baseImage, in: area, maximumSide: 1024) else { return nil }
        var result = Redaction.mosaic(of: pixels, size: PixelSize(width: Int(area.width), height: Int(area.height)), seed: Redaction.seed(for: id))
        if isSmooth {
            // Eight steps per tile are already smooth; Core Graphics fills in the rest.
            result = Redaction.smoothed(
                result, width: min(max(1, Int(area.width) / 4), result.width * 8), height: min(max(1, Int(area.height) / 4), result.height * 8)
            )
        }
        guard let image = Self.image(from: result, like: baseImage) else { return nil }
        redactions.withLock { cache in
            // A drag creates one entry per position; only the last few are worth keeping.
            if cache.count >= 24 { cache.removeAll() }
            cache[key] = image
        }
        return image
    }

    /// Reads an area given in pixels from the top left corner, reduced to `maximumSide` when it is larger.
    static func pixels(of image: CGImage, in area: CGRect, maximumSide: Int = .max) -> PixelBuffer? {
        guard let part = image.cropping(to: area) else { return nil }
        let size = PixelSize(width: part.width, height: part.height).fitted(longSide: maximumSide, shortSide: maximumSide)
        guard let context = CGContext.bitmap(width: size.width, height: size.height, like: image) else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .low
        context.draw(part, in: CGRect(origin: .zero, size: size.cgSize))
        guard let data = context.data else { return nil }
        var buffer = PixelBuffer(width: size.width, height: size.height)
        let rowLength = size.width * 4
        buffer.bytes.withUnsafeMutableBytes { output in
            guard let destination = output.baseAddress else { return }
            for row in 0..<size.height {
                (destination + row * rowLength).copyMemory(from: data + row * context.bytesPerRow, byteCount: rowLength)
            }
        }
        return buffer
    }

    static func image(from buffer: PixelBuffer, like image: CGImage? = nil) -> CGImage? {
        guard let context = CGContext.bitmap(width: buffer.width, height: buffer.height, like: image), let data = context.data else {
            return nil
        }
        let rowLength = buffer.width * 4
        buffer.bytes.withUnsafeBytes { input in
            guard let source = input.baseAddress else { return }
            for row in 0..<buffer.height {
                (data + row * context.bytesPerRow).copyMemory(from: source + row * rowLength, byteCount: rowLength)
            }
        }
        return context.makeImage()
    }

    /// Core Graphics draws images bottom up; this keeps them upright when the y axis points down.
    private static func draw(_ image: CGImage, in rect: CGRect, of context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    }
}
