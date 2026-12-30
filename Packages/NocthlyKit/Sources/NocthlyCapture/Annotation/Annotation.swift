import CoreGraphics
import Foundation

/// One mark on a capture. Coordinates are pixels of the base image, origin at the top left.
public struct Annotation: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case arrow, line, rectangle, ellipse, freehand, highlighter, text, step, blur, pixelate
    }

    public enum Shape: Codable, Hashable, Sendable {
        case arrow(start: CGPoint, end: CGPoint)
        case line(start: CGPoint, end: CGPoint)
        case rectangle(CGRect)
        case ellipse(CGRect)
        case freehand([CGPoint])
        case highlighter([CGPoint])
        /// Lines break only at "\n". The frame is what the text measures, see `AnnotationRenderer.fitText`.
        case text(String, frame: CGRect)
        case step(number: Int, center: CGPoint)
        case blur(CGRect)
        case pixelate(CGRect)
    }

    public enum Handle: Hashable, Sendable {
        case start, end
        case frame(RectHandle)
    }

    public var id: UUID
    public var shape: Shape
    public var style: AnnotationStyle

    public init(id: UUID = UUID(), shape: Shape, style: AnnotationStyle = AnnotationStyle()) {
        self.id = id
        self.shape = shape
        self.style = style
    }

    public var kind: Kind {
        switch shape {
        case .arrow: .arrow
        case .line: .line
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .freehand: .freehand
        case .highlighter: .highlighter
        case .text: .text
        case .step: .step
        case .blur: .blur
        case .pixelate: .pixelate
        }
    }

    // MARK: Measures

    /// The width of the drawn stroke.
    public var strokeWidth: CGFloat {
        kind == .highlighter ? style.lineWidth * 5 : style.lineWidth
    }

    /// The outline that selection handles sit on.
    public var bounds: CGRect {
        switch shape {
        case .arrow(let start, let end), .line(let start, let end):
            .spanning(start, end)
        case .rectangle(let rect), .ellipse(let rect), .blur(let rect), .pixelate(let rect), .text(_, let rect):
            rect.standardized
        case .freehand(let points), .highlighter(let points):
            Self.bounds(of: points)
        case .step(_, let center):
            CGRect(x: center.x - stepRadius, y: center.y - stepRadius, width: stepRadius * 2, height: stepRadius * 2)
        }
    }

    public var stepRadius: CGFloat { style.fontSize * 0.9 }

    static func bounds(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var low = first
        var high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// A stand-in used until the renderer measures the real text.
    static func estimatedTextSize(_ text: String, style: AnnotationStyle) -> CGSize {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let longest = lines.map(\.count).max() ?? 0
        let inset = textInset(for: style)
        return CGSize(
            width: max(style.fontSize * 0.5, CGFloat(longest) * style.fontSize * 0.6) + inset * 2,
            height: CGFloat(max(1, lines.count)) * style.fontSize * 1.25 + inset * 2
        )
    }

    /// Space between the text and the edge of its label.
    static func textInset(for style: AnnotationStyle) -> CGFloat { style.isFilled ? style.fontSize * 0.35 : 0 }

    /// Too small to be seen or meant: a click without a drag.
    var isNegligible: Bool {
        switch shape {
        case .arrow(let start, let end), .line(let start, let end): start.distance(to: end) < 4
        case .rectangle(let rect), .ellipse(let rect), .blur(let rect), .pixelate(let rect):
            rect.standardized.width < 4 || rect.standardized.height < 4
        case .freehand, .highlighter, .step: false
        case .text(let text, _): text.allSatisfy(\.isWhitespace)
        }
    }

    // MARK: Hit testing

    /// - Parameters:
    ///   - tolerance: how far from the drawing a click still counts, in image pixels.
    ///   - isSelected: a selected outline can also be grabbed from the inside.
    public func contains(_ point: CGPoint, tolerance: CGFloat, isSelected: Bool = false) -> Bool {
        let reach = strokeWidth / 2 + tolerance
        switch shape {
        case .arrow(let start, let end), .line(let start, let end):
            return point.distance(toSegmentFrom: start, to: end) <= reach
        case .freehand(let points), .highlighter(let points):
            guard points.count > 1 else { return points.first.map { $0.distance(to: point) <= reach } ?? false }
            return zip(points, points.dropFirst()).contains { point.distance(toSegmentFrom: $0, to: $1) <= reach }
        case .rectangle(let rect):
            let area = rect.standardized
            guard area.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
            if style.isFilled || isSelected { return true }
            guard area.width > reach * 2, area.height > reach * 2 else { return true }
            return !area.insetBy(dx: reach, dy: reach).contains(point)
        case .ellipse(let rect):
            let area = rect.standardized
            guard Self.ellipse(area.insetBy(dx: -reach, dy: -reach), contains: point) else { return false }
            if style.isFilled || isSelected { return true }
            guard area.width > reach * 2, area.height > reach * 2 else { return true }
            return !Self.ellipse(area.insetBy(dx: reach, dy: reach), contains: point)
        case .text(_, let rect), .blur(let rect), .pixelate(let rect):
            return rect.standardized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .step(_, let center):
            return center.distance(to: point) <= stepRadius + tolerance
        }
    }

    private static func ellipse(_ rect: CGRect, contains point: CGPoint) -> Bool {
        guard rect.width > 0, rect.height > 0 else { return false }
        let x = (point.x - rect.midX) / (rect.width / 2)
        let y = (point.y - rect.midY) / (rect.height / 2)
        return x * x + y * y <= 1
    }

    // MARK: Handles

    public var handles: [Handle] {
        switch shape {
        case .arrow, .line: [.start, .end]
        case .text, .step: RectHandle.corners.map(Handle.frame)
        case .rectangle, .ellipse, .freehand, .highlighter, .blur, .pixelate: RectHandle.allCases.map(Handle.frame)
        }
    }

    public func position(of handle: Handle) -> CGPoint {
        switch (handle, shape) {
        case (.start, .arrow(let start, _)), (.start, .line(let start, _)): start
        case (.end, .arrow(_, let end)), (.end, .line(_, let end)): end
        case (.frame(let corner), _): corner.position(in: bounds)
        case (.start, _): bounds.origin
        case (.end, _): CGPoint(x: bounds.maxX, y: bounds.maxY)
        }
    }

    public func handle(at point: CGPoint, tolerance: CGFloat) -> Handle? {
        let candidates = handles.map { (handle: $0, distance: position(of: $0).distance(to: point)) }.filter { $0.distance <= tolerance }
        func rank(_ handle: Handle) -> Int {
            if case .frame(let grip) = handle, !grip.isCorner { return 1 }
            return 0
        }
        return candidates.min { (rank($0.handle), $0.distance) < (rank($1.handle), $1.distance) }?.handle
    }

    // MARK: Changes

    public func moved(by offset: CGSize) -> Annotation {
        var copy = self
        switch shape {
        case .arrow(let start, let end): copy.shape = .arrow(start: start + offset, end: end + offset)
        case .line(let start, let end): copy.shape = .line(start: start + offset, end: end + offset)
        case .rectangle(let rect): copy.shape = .rectangle(rect.offsetBy(dx: offset.width, dy: offset.height))
        case .ellipse(let rect): copy.shape = .ellipse(rect.offsetBy(dx: offset.width, dy: offset.height))
        case .freehand(let points): copy.shape = .freehand(points.map { $0 + offset })
        case .highlighter(let points): copy.shape = .highlighter(points.map { $0 + offset })
        case .text(let text, let rect): copy.shape = .text(text, frame: rect.offsetBy(dx: offset.width, dy: offset.height))
        case .step(let number, let center): copy.shape = .step(number: number, center: center + offset)
        case .blur(let rect): copy.shape = .blur(rect.offsetBy(dx: offset.width, dy: offset.height))
        case .pixelate(let rect): copy.shape = .pixelate(rect.offsetBy(dx: offset.width, dy: offset.height))
        }
        return copy
    }

    /// - Parameter constrained: keeps the proportions, or snaps lines to steps of 45 degrees.
    public func resized(dragging handle: Handle, to point: CGPoint, constrained: Bool = false) -> Annotation {
        var copy = self
        let frame = bounds
        let ratio = constrained && frame.height > 0 ? frame.width / frame.height : nil
        func newFrame(_ grip: RectHandle) -> CGRect {
            frame.resized(dragging: grip, to: point, aspectRatio: ratio, minimum: 2)
        }
        switch (shape, handle) {
        case (.arrow(_, let end), .start):
            copy.shape = .arrow(start: constrained ? Self.snapped(point, around: end) : point, end: end)
        case (.arrow(let start, _), .end):
            copy.shape = .arrow(start: start, end: constrained ? Self.snapped(point, around: start) : point)
        case (.line(_, let end), .start):
            copy.shape = .line(start: constrained ? Self.snapped(point, around: end) : point, end: end)
        case (.line(let start, _), .end):
            copy.shape = .line(start: start, end: constrained ? Self.snapped(point, around: start) : point)
        case (.rectangle, .frame(let grip)): copy.shape = .rectangle(newFrame(grip))
        case (.ellipse, .frame(let grip)): copy.shape = .ellipse(newFrame(grip))
        case (.blur, .frame(let grip)): copy.shape = .blur(newFrame(grip))
        case (.pixelate, .frame(let grip)): copy.shape = .pixelate(newFrame(grip))
        case (.freehand(let points), .frame(let grip)):
            copy.shape = .freehand(Self.stretch(points, from: frame, to: newFrame(grip)))
        case (.highlighter(let points), .frame(let grip)):
            copy.shape = .highlighter(Self.stretch(points, from: frame, to: newFrame(grip)))
        case (.text(let text, _), .frame(let grip)):
            guard frame.width > 0, frame.height > 0 else { return self }
            let target = frame.resized(dragging: grip, to: point, aspectRatio: frame.width / frame.height, minimum: 2)
            let size = min(Self.fontSizes.upperBound, max(Self.fontSizes.lowerBound, style.fontSize * target.height / frame.height))
            let factor = size / style.fontSize
            copy.style.fontSize = size
            copy.shape = .text(text, frame: Self.anchored(CGSize(width: frame.width * factor, height: frame.height * factor), grip, in: frame))
        case (.step(let number, let center), .frame):
            let radius = max(abs(point.x - center.x), abs(point.y - center.y))
            copy.style.fontSize = min(Self.fontSizes.upperBound, max(Self.fontSizes.lowerBound, radius / 0.9))
            copy.shape = .step(number: number, center: center)
        default:
            return self
        }
        return copy
    }

    public static let fontSizes: ClosedRange<CGFloat> = 8...600

    /// `point` turned around `center` to the nearest multiple of 45 degrees.
    static func snapped(_ point: CGPoint, around center: CGPoint) -> CGPoint {
        let offset = point - center
        let length = offset.length
        guard length > 0 else { return point }
        let step = CGFloat.pi / 4
        let angle = (atan2(offset.height, offset.width) / step).rounded() * step
        return CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
    }

    /// A frame of `size` whose corner opposite to `grip` stays put.
    private static func anchored(_ size: CGSize, _ grip: RectHandle, in frame: CGRect) -> CGRect {
        CGRect(
            x: grip.unit.x == 0 ? frame.maxX - size.width : frame.minX,
            y: grip.unit.y == 0 ? frame.maxY - size.height : frame.minY,
            width: size.width, height: size.height
        )
    }

    private static func stretch(_ points: [CGPoint], from old: CGRect, to new: CGRect) -> [CGPoint] {
        points.map { point in
            CGPoint(
                x: old.width > 0 ? new.minX + (point.x - old.minX) / old.width * new.width : point.x,
                y: old.height > 0 ? new.minY + (point.y - old.minY) / old.height * new.height : point.y
            )
        }
    }
}
