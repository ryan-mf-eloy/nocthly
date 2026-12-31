import CoreGraphics
import Foundation

/// The marks on a capture and the crop, separate from the pixels: the original image never changes.
///
/// Coordinates are pixels of the base image, origin at the top left. Every change is one undo step, except
/// between `beginGesture()` and `endGesture()`, where a whole drag counts as one.
public struct AnnotationDocument: Codable, Hashable, Sendable {
    private struct Content: Codable, Hashable, Sendable {
        var crop: CGRect?
        var annotations: [Annotation] = []
    }

    /// What is being drawn right now and where the pointer went down.
    private struct Drawing: Hashable, Sendable {
        var id: UUID
        var origin: CGPoint
    }

    public static let undoLimit = 100
    /// Smallest side of a crop, in pixels.
    public static let minimumCrop: CGFloat = 8

    public let baseSize: CGSize
    public private(set) var selectedID: UUID?

    private var content = Content()
    private var undoStack: [Content] = []
    private var redoStack: [Content] = []
    private var gestureBase: Content?
    private var drawing: Drawing?

    /// - Parameter baseSize: the pixel size of the image under the annotations.
    public init(baseSize: CGSize) {
        self.baseSize = baseSize
    }

    // MARK: Codable. Undo history and selection belong to the editing session, not to the file.

    private enum CodingKeys: String, CodingKey { case baseSize, crop, annotations }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(baseSize: try values.decode(CGSize.self, forKey: .baseSize))
        content.annotations = try values.decode([Annotation].self, forKey: .annotations)
        content.crop = clampedCrop(try values.decodeIfPresent(CGRect.self, forKey: .crop))
        Self.renumber(&content.annotations)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(baseSize, forKey: .baseSize)
        try values.encodeIfPresent(content.crop, forKey: .crop)
        try values.encode(content.annotations, forKey: .annotations)
    }

    // MARK: Reading

    /// Back to front.
    public var annotations: [Annotation] { content.annotations }
    /// `nil` when the whole image is kept.
    public var crop: CGRect? { content.crop }
    public var baseRect: CGRect { CGRect(origin: .zero, size: baseSize) }
    /// The part of the image that is exported.
    public var visibleRect: CGRect { content.crop ?? baseRect }
    public var outputSize: PixelSize {
        PixelSize(width: Int(visibleRect.width.rounded()), height: Int(visibleRect.height.rounded()))
    }
    /// True when exporting would give back the original image.
    public var isPristine: Bool { content.crop == nil && content.annotations.isEmpty }

    public subscript(id: UUID) -> Annotation? { content.annotations.first { $0.id == id } }
    public var selected: Annotation? { selectedID.flatMap { self[$0] } }

    // MARK: Selection and hit testing

    public mutating func select(_ id: UUID?) {
        selectedID = id.flatMap { self[$0]?.id }
    }

    /// The frontmost annotation under `point`. Where nothing is drawn, the inside of the selected outline counts too.
    public func annotation(at point: CGPoint, tolerance: CGFloat = 6) -> UUID? {
        if let hit = content.annotations.last(where: { $0.contains(point, tolerance: tolerance) }) { return hit.id }
        if let selected, selected.contains(point, tolerance: tolerance, isSelected: true) { return selected.id }
        return nil
    }

    /// The grip of the selected annotation under `point`.
    public func handle(at point: CGPoint, tolerance: CGFloat = 10) -> Annotation.Handle? {
        selected?.handle(at: point, tolerance: tolerance)
    }

    // MARK: Changing

    /// Adds on top and selects it. Steps take the next number.
    @discardableResult
    public mutating func add(_ annotation: Annotation) -> UUID {
        perform { content in
            var annotation = annotation
            if case .step(_, let center) = annotation.shape {
                annotation.shape = .step(number: Self.stepCount(content.annotations) + 1, center: center)
            }
            content.annotations.append(annotation)
        }
        selectedID = annotation.id
        return annotation.id
    }

    /// Adds text whose top left corner is at `point`. Blank text is ignored.
    @discardableResult
    public mutating func addText(_ text: String, at point: CGPoint, style: AnnotationStyle) -> UUID? {
        let frame = CGRect(origin: point, size: Annotation.estimatedTextSize(text, style: style))
        let annotation = Annotation(shape: .text(text, frame: frame), style: style)
        guard !annotation.isNegligible else { return nil }
        return add(annotation)
    }

    /// Replaces the words of a text annotation. Blank text removes it.
    public mutating func setText(_ text: String, for id: UUID) {
        guard case .text(_, let frame)? = self[id]?.shape else { return }
        if text.allSatisfy(\.isWhitespace) { return remove(id) }
        update(id) {
            let size = Annotation.estimatedTextSize(text, style: $0.style)
            $0.shape = .text(text, frame: CGRect(origin: frame.origin, size: size))
        }
    }

    /// Applies the size a renderer measured. Not a change the person made, so it is not an undo step.
    public mutating func setTextSize(_ size: CGSize, for id: UUID) {
        guard let index = content.annotations.firstIndex(where: { $0.id == id }),
              case .text(let text, let frame) = content.annotations[index].shape
        else { return }
        content.annotations[index].shape = .text(text, frame: CGRect(origin: frame.origin, size: size))
    }

    public mutating func setStyle(_ style: AnnotationStyle, for id: UUID) {
        update(id) { annotation in
            if case .text(let text, let frame) = annotation.shape,
               style.fontSize != annotation.style.fontSize || style.isFilled != annotation.style.isFilled {
                let size = Annotation.estimatedTextSize(text, style: style)
                annotation.shape = .text(text, frame: CGRect(origin: frame.origin, size: size))
            }
            annotation.style = style
        }
    }

    /// During a gesture the offset counts from where the gesture began, the way drag gestures report it.
    public mutating func move(_ id: UUID, by offset: CGSize) {
        guard let start = startingPoint(of: id) else { return }
        update(id) { $0.shape = start.moved(by: offset).shape }
    }

    /// Drags a grip to `point`. During a gesture the original size is the one the gesture began with.
    /// - Parameter constrained: keeps the proportions, or snaps lines to steps of 45 degrees.
    public mutating func resize(_ id: UUID, dragging handle: Annotation.Handle, to point: CGPoint, constrained: Bool = false) {
        guard let start = startingPoint(of: id) else { return }
        update(id) { $0 = start.resized(dragging: handle, to: point, constrained: constrained) }
    }

    public mutating func remove(_ id: UUID) {
        guard self[id] != nil else { return }
        perform { $0.annotations.removeAll { $0.id == id } }
    }

    public mutating func removeAll() {
        perform { $0.annotations.removeAll() }
    }

    /// Puts a copy on top, slightly offset, and selects it.
    @discardableResult
    public mutating func duplicate(_ id: UUID, offset: CGSize = CGSize(width: 24, height: 24)) -> UUID? {
        guard var copy = self[id]?.moved(by: offset) else { return nil }
        copy.id = UUID()
        return add(copy)
    }

    // MARK: Order

    public mutating func bringToFront(_ id: UUID) { reorder(id) { _, count in count - 1 } }
    public mutating func sendToBack(_ id: UUID) { reorder(id) { _, _ in 0 } }
    public mutating func bringForward(_ id: UUID) { reorder(id) { index, count in min(count - 1, index + 1) } }
    public mutating func sendBackward(_ id: UUID) { reorder(id) { index, _ in max(0, index - 1) } }

    private mutating func reorder(_ id: UUID, to target: (_ index: Int, _ count: Int) -> Int) {
        guard let index = content.annotations.firstIndex(where: { $0.id == id }) else { return }
        let destination = target(index, content.annotations.count)
        perform { $0.annotations.insert($0.annotations.remove(at: index), at: destination) }
    }

    // MARK: Numbered steps

    /// Gives a step another number; the ones in between shift so that the sequence has no gaps.
    public mutating func setStepNumber(_ number: Int, for id: UUID) {
        guard case .step(let current, let center)? = self[id]?.shape else { return }
        let target = min(max(1, number), Self.stepCount(content.annotations))
        guard target != current else { return }
        perform { content in
            for index in content.annotations.indices {
                guard case .step(let other, let position) = content.annotations[index].shape else { continue }
                if content.annotations[index].id == id {
                    content.annotations[index].shape = .step(number: target, center: center)
                } else if other > current, other <= target {
                    content.annotations[index].shape = .step(number: other - 1, center: position)
                } else if other < current, other >= target {
                    content.annotations[index].shape = .step(number: other + 1, center: position)
                }
            }
        }
    }

    private static func stepCount(_ annotations: [Annotation]) -> Int {
        annotations.count { $0.kind == .step }
    }

    private static func renumber(_ annotations: inout [Annotation]) {
        let steps = annotations.indices.compactMap { index -> (index: Int, number: Int)? in
            guard case .step(let number, _) = annotations[index].shape else { return nil }
            return (index, number)
        }
        for (position, step) in steps.sorted(by: { ($0.number, $0.index) < ($1.number, $1.index) }).enumerated() {
            guard case .step(let number, let center) = annotations[step.index].shape, number != position + 1 else { continue }
            annotations[step.index].shape = .step(number: position + 1, center: center)
        }
    }

    // MARK: Crop

    /// Keeps only `rect`, rounded to whole pixels. `nil`, or the whole image, removes the crop.
    public mutating func setCrop(_ rect: CGRect?) {
        let crop = clampedCrop(rect)
        perform { $0.crop = crop }
    }

    private func clampedCrop(_ rect: CGRect?) -> CGRect? {
        guard let rect, rect.standardized.intersects(baseRect) else { return nil }
        let inside = rect.standardized.intersection(baseRect)
        let smallest = CGSize(width: min(Self.minimumCrop, baseSize.width), height: min(Self.minimumCrop, baseSize.height))
        let left = inside.minX.rounded()
        let top = inside.minY.rounded()
        let area = CGRect(
            x: left, y: top,
            width: max(smallest.width, inside.maxX.rounded() - left),
            height: max(smallest.height, inside.maxY.rounded() - top)
        ).moved(inside: baseRect)
        return area == baseRect ? nil : area
    }

    // MARK: Drawing

    /// Starts a new annotation where the pointer went down and opens a gesture. Text has no drag phase and
    /// returns `nil`: use `addText` when the person finishes typing.
    @discardableResult
    public mutating func beginDrawing(_ kind: Annotation.Kind, at point: CGPoint, style: AnnotationStyle) -> UUID? {
        let empty = CGRect(origin: point, size: .zero)
        let shape: Annotation.Shape
        switch kind {
        case .arrow: shape = .arrow(start: point, end: point)
        case .line: shape = .line(start: point, end: point)
        case .rectangle: shape = .rectangle(empty)
        case .ellipse: shape = .ellipse(empty)
        case .freehand: shape = .freehand([point])
        case .highlighter: shape = .highlighter([point])
        case .step: shape = .step(number: 0, center: point)
        case .blur: shape = .blur(empty)
        case .pixelate: shape = .pixelate(empty)
        case .text: return nil
        }
        beginGesture()
        let id = add(Annotation(shape: shape, style: style))
        drawing = Drawing(id: id, origin: point)
        return id
    }

    /// - Parameter constrained: squares, circles and lines in steps of 45 degrees.
    public mutating func continueDrawing(to point: CGPoint, constrained: Bool = false) {
        guard let drawing else { return }
        let origin = drawing.origin
        let end = constrained ? Annotation.snapped(point, around: origin) : point
        let rect = CGRect.spanning(origin, point, aspectRatio: constrained ? 1 : nil)
        update(drawing.id) { annotation in
            switch annotation.shape {
            case .arrow: annotation.shape = .arrow(start: origin, end: end)
            case .line: annotation.shape = .line(start: origin, end: end)
            case .rectangle: annotation.shape = .rectangle(rect)
            case .ellipse: annotation.shape = .ellipse(rect)
            case .blur: annotation.shape = .blur(rect)
            case .pixelate: annotation.shape = .pixelate(rect)
            case .freehand(let points): annotation.shape = .freehand(Self.extended(points, to: end, straight: constrained))
            case .highlighter(let points): annotation.shape = .highlighter(Self.extended(points, to: end, straight: constrained))
            case .step(let number, _): annotation.shape = .step(number: number, center: point)
            case .text: break
            }
        }
    }

    /// Closes the gesture. Returns false when the shape was too small to mean anything and was dropped.
    @discardableResult
    public mutating func endDrawing() -> Bool {
        guard let drawing else { return false }
        self.drawing = nil
        if self[drawing.id]?.isNegligible ?? true {
            cancelGesture()
            return false
        }
        endGesture()
        return true
    }

    private static func extended(_ points: [CGPoint], to point: CGPoint, straight: Bool) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [point] }
        if straight { return [first, point] }
        // Points closer than this add nothing but weight.
        return last.distance(to: point) < 1.5 ? points : points + [point]
    }

    // MARK: Undo

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Everything until `endGesture()` becomes one undo step.
    public mutating func beginGesture() {
        if gestureBase == nil { gestureBase = content }
    }

    public mutating func endGesture() {
        guard let base = gestureBase else { return }
        gestureBase = nil
        drawing = nil
        record(base)
    }

    /// Goes back to where the gesture began and leaves no undo step.
    public mutating func cancelGesture() {
        guard let base = gestureBase else { return }
        gestureBase = nil
        drawing = nil
        content = base
        dropLostSelection()
    }

    public mutating func undo() {
        if gestureBase != nil { return cancelGesture() }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(content)
        content = previous
        dropLostSelection()
    }

    public mutating func redo() {
        guard gestureBase == nil, let next = redoStack.popLast() else { return }
        undoStack.append(content)
        content = next
        dropLostSelection()
    }

    private mutating func update(_ id: UUID, _ change: (inout Annotation) -> Void) {
        guard let index = content.annotations.firstIndex(where: { $0.id == id }) else { return }
        perform { change(&$0.annotations[index]) }
    }

    private mutating func perform(_ change: (inout Content) -> Void) {
        let before = content
        change(&content)
        Self.renumber(&content.annotations)
        if gestureBase == nil { record(before) }
        dropLostSelection()
    }

    private mutating func record(_ before: Content) {
        guard before != content else { return }
        undoStack.append(before)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// The annotation as it was when the gesture began, or as it is now outside a gesture.
    private func startingPoint(of id: UUID) -> Annotation? {
        gestureBase?.annotations.first { $0.id == id } ?? self[id]
    }

    private mutating func dropLostSelection() {
        if let selectedID, self[selectedID] == nil { self.selectedID = nil }
    }
}
