import AppKit
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The image being edited.
struct AnnotationCanvas: NSViewRepresentable {
    let model: AnnotationEditorModel

    func makeNSView(context: Context) -> AnnotationCanvasView { AnnotationCanvasView(model: model) }
    func updateNSView(_ view: AnnotationCanvasView, context: Context) {}
}

/// Draws the document with the same renderer that exports it, and turns pointer and keys into calls to the model.
///
/// It keeps a copy of what it drew last. Comparing it with the model tells which part to redraw, so that a drag
/// repaints the mark and not a 5K image.
final class AnnotationCanvasView: NSView, NSTextViewDelegate, TakesFingers {
    private struct Drawn {
        var document: AnnotationDocument
        var viewport: EditorViewport
        var crop: CGRect?
        var hidden: UUID?
    }

    private let model: AnnotationEditorModel
    private var drawn: Drawn?
    private var textView: CanvasTextView?
    private var pointerArea: NSTrackingArea?
    private var isSpaceDown = false
    /// Where the last drag event was, while a drag moves the image.
    private var panPoint: CGPoint?

    private static let gripSide: CGFloat = 10
    private static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    /// Under white lines, so that they show on a white image too.
    private static let shade = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.4)

    init(model: AnnotationEditorModel) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(L("Imagem em edição", "Image being edited"))
        model.onRedraw = { [weak self] in self?.refresh() }
        model.onFocus = { [weak self] in self?.takeFocus() }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        takeFocus()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        model.resize(to: newSize)
    }

    /// Single-key shortcuts need the keyboard here whenever no text is being typed.
    func takeFocus() {
        guard let window, textView == nil, window.firstResponder !== self else { return }
        window.makeFirstResponder(self)
    }

    // MARK: Redrawing

    private func refresh() {
        updateTextView()
        let new = Drawn(document: model.document, viewport: model.viewport, crop: model.cropDraft, hidden: model.typing?.id)
        let old = drawn
        drawn = new
        guard let old, old.viewport == new.viewport, old.crop == new.crop, old.hidden == new.hidden,
              old.document.crop == new.document.crop, old.document.baseSize == new.document.baseSize
        else { return needsDisplay = true }
        if let area = Self.difference(old.document, new.document) {
            // Grips keep their size on screen, whatever the zoom.
            setNeedsDisplay(new.viewport.toView(area).insetBy(dx: -Self.gripSide, dy: -Self.gripSide))
        }
    }

    /// The part of the image, in its pixels, where two versions of a document look different.
    static func difference(_ old: AnnotationDocument, _ new: AnnotationDocument) -> CGRect? {
        var area = CGRect.null
        if old.annotations != new.annotations {
            let before = Dictionary(old.annotations.map { ($0.id, $0) }) { first, _ in first }
            let after = Dictionary(new.annotations.map { ($0.id, $0) }) { first, _ in first }
            for (id, annotation) in before where after[id] != annotation { area = area.union(extent(annotation)) }
            for (id, annotation) in after where before[id] != annotation { area = area.union(extent(annotation)) }
            // Same marks in another order.
            if area.isNull { new.annotations.forEach { area = area.union(extent($0)) } }
        }
        if old.selectedID != new.selectedID || old.selected != new.selected {
            for annotation in [old.selected, new.selected].compactMap(\.self) { area = area.union(extent(annotation)) }
        }
        return area.isNull ? nil : area
    }

    /// Everything a mark paints: strokes and arrow heads go past its outline.
    private static func extent(_ annotation: Annotation) -> CGRect {
        let margin = max(annotation.strokeWidth, annotation.style.lineWidth * 3, 8) + 4
        return annotation.bounds.insetBy(dx: -margin, dy: -margin)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let drawn, let renderer = model.renderer else { return }
        let viewport = drawn.viewport
        let frame = viewport.frame
        context.clip(to: dirtyRect)
        renderer.draw(drawn.document, in: context, rect: frame, visibleRect: viewport.visible, hiding: drawn.hidden)
        // Dark captures would otherwise melt into the panel.
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.13))
        context.stroke(frame.insetBy(dx: -0.5, dy: -0.5), width: 1)
        if let crop = drawn.crop {
            drawCrop(viewport.toView(crop), image: frame, in: context)
        } else if drawn.hidden == nil, let selected = drawn.document.selected {
            drawSelection(selected, viewport, in: context)
        }
    }

    private func drawSelection(_ annotation: Annotation, _ viewport: EditorViewport, in context: CGContext) {
        let isLine = annotation.kind == .arrow || annotation.kind == .line
        if !isLine {
            let outline = viewport.toView(annotation.bounds)
            context.setStrokeColor(Self.shade)
            context.stroke(outline, width: 2.5)
            context.setStrokeColor(Self.white)
            context.stroke(outline, width: 1)
        }
        for handle in annotation.handles {
            drawGrip(at: viewport.toView(annotation.position(of: handle)), in: context)
        }
    }

    private func drawGrip(at point: CGPoint, in context: CGContext) {
        let side = Self.gripSide
        let circle = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        context.setFillColor(Self.shade)
        context.fillEllipse(in: circle.insetBy(dx: -1, dy: -1))
        context.setFillColor(Self.white)
        context.fillEllipse(in: circle)
    }

    private func drawCrop(_ rect: CGRect, image: CGRect, in context: CGContext) {
        let shade = PickerLayout.shade(around: rect.offsetBy(dx: -image.minX, dy: -image.minY), in: image.size)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6))
        for part in shade where part.width > 0 && part.height > 0 { context.fill(part.offsetBy(dx: image.minX, dy: image.minY)) }

        let thirds = CGMutablePath()
        for third in 1...2 {
            let x = (rect.minX + rect.width * CGFloat(third) / 3).rounded() + 0.5
            let y = (rect.minY + rect.height * CGFloat(third) / 3).rounded() + 0.5
            thirds.move(to: CGPoint(x: x, y: rect.minY))
            thirds.addLine(to: CGPoint(x: x, y: rect.maxY))
            thirds.move(to: CGPoint(x: rect.minX, y: y))
            thirds.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        draw(thirds, width: 1, opacity: 0.28, in: context)
        draw(CGPath(rect: rect, transform: nil), width: 1, opacity: 0.9, in: context)

        // Heavier corners and middles are the places to grab.
        let grips = CGMutablePath()
        let arm = min(18, rect.width / 4, rect.height / 4)
        for corner in RectHandle.corners {
            let point = corner.position(in: rect)
            let inward = CGPoint(x: point.x < rect.midX ? arm : -arm, y: point.y < rect.midY ? arm : -arm)
            grips.move(to: CGPoint(x: point.x, y: point.y + inward.y))
            grips.addLine(to: point)
            grips.addLine(to: CGPoint(x: point.x + inward.x, y: point.y))
        }
        for side in RectHandle.allCases where !side.isCorner {
            let point = side.position(in: rect)
            let isVertical = side == .left || side == .right
            grips.move(to: CGPoint(x: point.x - (isVertical ? 0 : arm / 2), y: point.y - (isVertical ? arm / 2 : 0)))
            grips.addLine(to: CGPoint(x: point.x + (isVertical ? 0 : arm / 2), y: point.y + (isVertical ? arm / 2 : 0)))
        }
        draw(grips, width: 4, opacity: 1, in: context)
    }

    /// White, over a wider dark line.
    private func draw(_ path: CGPath, width: CGFloat, opacity: CGFloat, in context: CGContext) {
        for isUnder in [true, false] {
            let tone: CGFloat = isUnder ? 0 : 1
            context.addPath(path)
            context.setStrokeColor(CGColor(srgbRed: tone, green: tone, blue: tone, alpha: isUnder ? opacity * 0.4 : opacity))
            context.setLineWidth(isUnder ? width + 2 : width)
            context.strokePath()
        }
    }

    // MARK: Pointer

    private func point(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseDown(with event: NSEvent) {
        let point = point(of: event)
        let wasTyping = textView != nil
        if !wasTyping { window?.makeFirstResponder(self) }
        if isSpaceDown || !model.pointerDown(at: model.viewport.toImage(point), clicks: event.clickCount) {
            guard model.viewport.canPan else { return }
            panPoint = point
            NSCursor.closedHand.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = point(of: event)
        if let last = panPoint {
            panPoint = point
            model.pan(by: CGSize(width: point.x - last.x, height: point.y - last.y))
        } else {
            model.pointerDragged(to: model.viewport.toImage(point), constrained: event.modifierFlags.contains(.shift))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if panPoint != nil { panPoint = nil } else { model.pointerUp() }
        updateCursor(at: point(of: event))
    }

    var movesWithFingers: Bool { model.viewport.canPan }

    override func scrollWheel(with event: NSEvent) {
        let unit: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
        if event.modifierFlags.contains(.command) {
            model.zoom(by: exp(event.scrollingDeltaY * unit * 0.008), around: point(of: event))
        } else {
            model.pan(by: CGSize(width: event.scrollingDeltaX * unit, height: event.scrollingDeltaY * unit))
        }
    }

    override func magnify(with event: NSEvent) { model.zoom(by: 1 + event.magnification, around: point(of: event)) }
    override func smartMagnify(with event: NSEvent) { model.toggleZoom(around: point(of: event)) }

    // MARK: Cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil
        )
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(at: point(of: event)) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    private func updateCursor(at point: CGPoint) {
        guard model.phase == .ready, bounds.contains(point) else { return }
        cursor(at: point).set()
    }

    private func cursor(at point: CGPoint) -> NSCursor {
        if isSpaceDown { return .openHand }
        let viewport = model.viewport
        let place = viewport.toImage(point)
        let grip = viewport.toImage(length: 10)
        if let crop = model.cropDraft {
            if let handle = RectHandle.at(place, of: crop, tolerance: grip * 1.4) { return .resizing(handle) }
            return crop.contains(place) && crop != model.document.baseRect ? .openHand : .crosshair
        }
        if let handle = model.document.handle(at: place, tolerance: grip) {
            if case .frame(let side) = handle { return .resizing(side) }
            return .crosshair
        }
        switch model.tool {
        case .select: return model.document.annotation(at: place, tolerance: viewport.toImage(length: 7)) == nil ? .arrow : .openHand
        case .text: return .iBeam
        default: return .crosshair
        }
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let key = KeyInput(event)
        if key.code == KeyInput.Code.space, key.modifiers.isEmpty {
            isSpaceDown = true
            return NSCursor.openHand.set()
        }
        // A key that means nothing here goes up to the panel: unused Esc goes back.
        guard let command = EditorCommand(key), model.perform(command) else { return super.keyDown(with: event) }
    }

    override func keyUp(with event: NSEvent) {
        guard event.keyCode == KeyInput.Code.space else { return super.keyUp(with: event) }
        isSpaceDown = false
        if let window { updateCursor(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    /// Reaches every view of the window, whoever has the keyboard.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, let command = EditorCommand(KeyInput(event)), event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        if window?.firstResponder is NSText {
            // Undo, copy and the rest are about the text being typed.
            switch command {
            case .save, .saveCopy, .close, .zoomIn, .zoomOut, .zoomToFit: break
            default: return super.performKeyEquivalent(with: event)
            }
        }
        return model.perform(command) || super.performKeyEquivalent(with: event)
    }

    // MARK: Text

    private func updateTextView() {
        guard let typing = model.typing else {
            guard let textView else { return }
            self.textView = nil
            textView.delegate = nil
            textView.removeFromSuperview()
            return takeFocus()
        }
        let view = textView ?? CanvasTextView(onFinish: { [weak model] in model?.finishTyping() })
        view.show(typing, viewport: model.viewport)
        guard textView == nil else { return }
        textView = view
        view.string = typing.text
        view.delegate = self
        addSubview(view)
        window?.makeFirstResponder(view)
        view.selectAll(nil)
    }

    func textDidChange(_ notification: Notification) {
        guard let textView else { return }
        model.type(textView.string)
    }
}

extension NSCursor {
    static func resizing(_ handle: RectHandle) -> NSCursor {
        let position: FrameResizePosition = switch handle {
        case .topLeft: .topLeft
        case .top: .top
        case .topRight: .topRight
        case .right: .right
        case .bottomRight: .bottomRight
        case .bottom: .bottom
        case .bottomLeft: .bottomLeft
        case .left: .left
        }
        return .frameResize(position: position, directions: .all)
    }
}
