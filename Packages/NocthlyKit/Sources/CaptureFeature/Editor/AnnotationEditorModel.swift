import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import Observation

/// One capture being edited: the document, the tool in hand and what is on screen.
///
/// The canvas forwards pointer and keys in pixels of the image and draws what the model says.
@Observable
final class AnnotationEditorModel {
    nonisolated enum Phase: Hashable, Sendable {
        case loading
        case ready
        case failed(String)
    }

    /// Text being typed over the image.
    nonisolated struct TextEditing: Hashable, Sendable {
        /// The annotation being changed; `nil` for a new one.
        var id: UUID?
        var origin: CGPoint
        var text: String
        var style: AnnotationStyle
    }

    nonisolated enum Work: Hashable, Sendable { case finishing, copying, saving, sending, attaching }

    /// The words of the image, on their way or read.
    nonisolated enum FoundText: Hashable, Sendable {
        case reading
        /// On the clipboard already.
        case found(String)
    }

    private enum Interaction {
        case drawing
        case moving(UUID, from: CGPoint)
        case resizing(UUID, Annotation.Handle)
        case croppingEdge(RectHandle, from: CGRect)
        case movingCrop(from: CGRect, pointer: CGPoint)
        case drawingCrop(anchor: CGPoint)
    }

    // MARK: State

    var item: CaptureItem
    private(set) var phase: Phase = .loading
    @ObservationIgnored private(set) var renderer: AnnotationRenderer?
    private(set) var document = AnnotationDocument(baseSize: .zero)
    private(set) var viewport = EditorViewport(visible: .zero, imageScale: 1)
    private(set) var tool: EditorTool = .arrow
    private(set) var typing: TextEditing?
    /// The area being chosen with the crop tool.
    private(set) var cropDraft: CGRect?
    /// What the file has. Empty for a file that was never written over.
    private(set) var onDisk = EditorContent()
    /// What closing would not lose: the file, or a copy of it.
    private(set) var safe = EditorContent()
    /// For what is drawn next, where it was chosen in this editor.
    private var styles: [Annotation.Kind: AnnotationStyle] = [:]
    /// A small picture to look at while the file is read.
    let preview: CGImage?

    var work: Work?
    /// The panel closed or shows something else. What was going on ends, and is told in a notice.
    private(set) var isAway = false
    var text: FoundText?
    var toast: NToastItem?
    var recentNotes: [Note] = []

    let services: AppServices
    let settings: SettingsStore
    let notch: NotchModel
    let copier: CaptureCopier
    let files: CaptureFiles
    @ObservationIgnored let drafts: CaptureDrafts
    @ObservationIgnored let memory: EditorMemory
    /// Closes the window, or goes back to the library.
    @ObservationIgnored var onClose: () -> Void = {}
    /// The same, with the image copied and saved.
    @ObservationIgnored var onDone: () -> Void = {}
    /// Redraws the canvas; it finds out by itself what changed.
    @ObservationIgnored var onRedraw: () -> Void = {}
    /// Gives the keyboard back to the canvas after a menu or a question took it.
    @ObservationIgnored var onFocus: () -> Void = {}
    @ObservationIgnored var textTask: Task<Void, Never>?
    /// The last copy made to be dragged, and what it shows.
    @ObservationIgnored var dragged: (content: EditorContent, url: URL)?
    @ObservationIgnored private var image: CapturedImage?
    @ObservationIgnored private var interaction: Interaction?
    @ObservationIgnored private var toolBeforeCrop: EditorTool = .select
    @ObservationIgnored private var insets = EditorViewport.Insets()
    /// The document that the file shows, when it is not the bare image.
    @ObservationIgnored private var saved: AnnotationDocument?

    /// - Parameter image: the capture just taken; without it the file is read.
    init(
        item: CaptureItem, image: CapturedImage? = nil, services: AppServices, settings: SettingsStore,
        notch: NotchModel, preview: CGImage? = nil, drafts: CaptureDrafts = .shared, memory: EditorMemory = .shared,
        copier: CaptureCopier? = nil
    ) {
        self.item = item
        self.image = image
        self.preview = preview
        self.memory = memory
        self.services = services
        self.settings = settings
        self.notch = notch
        self.drafts = drafts
        self.copier = copier ?? CaptureCopier(system: services.system)
        files = (services.capture as? any DetailedCaptureService)?.files ?? CaptureFiles()
        if let image { open(image) }
    }

    // MARK: Loading

    func load() async {
        guard phase != .ready else { return }
        if let image { return open(image) }
        phase = .loading
        do {
            let image = try await CaptureStore.load(item.fileURL)
            guard !Task.isCancelled else { return }
            open(image)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(CaptureText.message(for: error))
        }
    }

    private func open(_ image: CapturedImage) {
        let draft = drafts[item.id]
        let renderer = draft?.original ?? AnnotationRenderer(base: image)
        self.image = nil
        self.renderer = renderer
        document = renderer.newDocument()
        // A draft of another version of the file would land in the wrong places.
        if let draft, draft.document.baseSize == document.baseSize {
            document = draft.document
            onDisk = draft.onDisk
            safe = draft.onDisk
            saved = draft.saved
        }
        let container = viewport.container
        viewport = EditorViewport(visible: document.visibleRect, imageScale: scale, insets: insets)
        viewport.resize(to: container)
        phase = .ready
        onRedraw()
    }

    /// Pixels per point of the capture.
    var scale: CGFloat { renderer?.base.scale ?? 1 }

    // MARK: Changes

    private var content: EditorContent { EditorContent(document) }

    /// There is something to lose by closing.
    var isDirty: Bool { phase == .ready && (content != safe || hasTypedText) }
    /// There is something to write into the file.
    var differsFromFile: Bool { phase == .ready && (content != onDisk || hasTypedText) }

    private var hasTypedText: Bool {
        guard let typing else { return false }
        guard let before = typing.id.flatMap({ document[$0] }) else { return !typing.text.allSatisfy(\.isWhitespace) }
        return typing.text != Self.text(of: before) || typing.style != before.style
    }

    /// The file shows this document now.
    func fileChanged(to document: AnnotationDocument) {
        saved = document
        onDisk = EditorContent(document)
        madeSafe(onDisk)
    }

    func madeSafe(_ content: EditorContent) {
        safe = content
        if !isDirty { drafts.remove(item.id) }
    }

    /// Leaves unsaved changes where the next editor of this capture finds them.
    func keepDraft() {
        guard phase == .ready else { return }
        commitPending()
        guard isDirty else { return drafts.remove(item.id) }
        var document = document
        document.select(nil)
        drafts.keep(
            CaptureDrafts.Draft(document: document, onDisk: onDisk, saved: saved, original: onDisk == EditorContent() ? nil : renderer),
            for: item.id
        )
    }

    /// On screen in the panel.
    func appear() {
        isAway = false
        drafts.onScreen = self
    }

    /// The panel closes with any click outside.
    func disappear() {
        isAway = true
        if drafts.onScreen === self { drafts.onScreen = nil }
        keepDraft()
    }

    /// Leaves without asking: what was not saved waits in a draft, and the library marks the capture.
    func close() {
        keepDraft()
        onClose()
    }

    /// Back to what the file shows, with a way to regret it.
    func discard() {
        guard phase == .ready, isDirty, let renderer else { return }
        commitPending()
        let before = document
        document = saved ?? renderer.newDocument()
        document.select(nil)
        viewport.show(document.visibleRect)
        drafts.remove(item.id)
        onRedraw()
        toast = NToastItem(L("Alterações descartadas", "Changes discarded"), duration: 6) { [weak self] in self?.restore(before) }
    }

    private func restore(_ document: AnnotationDocument) {
        self.document = document
        viewport.show(document.visibleRect)
        onRedraw()
    }

    /// Finishes what is half done, so that what leaves the editor is what is on screen.
    func commitPending() {
        finishTyping()
        if cropDraft != nil { applyCrop() }
        endInteraction()
    }

    private func change(_ body: (inout AnnotationDocument) -> Void) {
        body(&document)
        if cropDraft == nil { viewport.show(document.visibleRect) }
        onRedraw()
    }

    func undo() {
        if typing != nil { return cancelTyping() }
        // In the middle of a drag, or of choosing a crop, that is what goes back.
        if cancelInteraction() { return }
        if cropDraft != nil { return cancelCrop() }
        change { $0.undo() }
    }

    func redo() {
        guard interaction == nil, cropDraft == nil else { return }
        change { $0.redo() }
    }

    // MARK: Tools and style

    func choose(_ tool: EditorTool) {
        guard phase == .ready, tool != self.tool else { return }
        finishTyping()
        endInteraction()
        if self.tool == .crop { applyCrop() }
        if tool == .crop {
            toolBeforeCrop = self.tool
            cropDraft = document.visibleRect
            document.select(nil)
            viewport.show(document.baseRect)
        } else if tool != .select {
            document.select(nil)
        }
        self.tool = tool
        memory.keep(tool)
        onRedraw()
    }

    /// The button of a group brings the variant used last.
    func choose(group: EditorToolGroup) { choose(shown(group)) }

    func shown(_ group: EditorToolGroup) -> EditorTool { tool.group == group ? tool : memory.tool(of: group) }

    /// The kind whose style the toolbar shows: the selection's, or what would be drawn next.
    var styledKind: Annotation.Kind? {
        if typing != nil { return .text }
        return document.selected?.kind ?? (tool == .text ? .text : tool.kind)
    }

    var currentStyle: AnnotationStyle {
        if let typing { return typing.style }
        if let selected = document.selected { return selected.style }
        return style(for: styledKind ?? .arrow)
    }

    func style(for kind: Annotation.Kind) -> AnnotationStyle { styles[kind] ?? memory.style(for: kind, scale: scale) }

    func setColor(_ color: AnnotationColor) { restyle { $0.color = color } }

    func setWeight(_ weight: EditorWeight) {
        let scale = scale
        restyle { $0 = weight.applied(to: $0, scale: scale) }
    }

    func toggleFill() {
        guard styledKind?.hasFill == true else { return }
        restyle { $0.isFilled.toggle() }
    }

    var weight: EditorWeight { EditorWeight(of: currentStyle, isSized: styledKind?.isSized ?? false, scale: scale) }

    /// Changes the selection and what is drawn next, so that the choice sticks.
    private func restyle(_ change: (inout AnnotationStyle) -> Void) {
        guard phase == .ready, let kind = styledKind else { return }
        if var typing {
            change(&typing.style)
            self.typing = typing
        } else if let id = document.selectedID, var style = document.selected?.style {
            change(&style)
            self.change { document in
                document.setStyle(style, for: id)
                AnnotationRenderer.fitText(in: &document)
            }
        }
        var next = style(for: kind)
        change(&next)
        styles[kind] = next
        memory.keep(next, for: kind, scale: scale)
        onRedraw()
    }

    private func shiftWeight(by step: Int) {
        guard let next = EditorWeight(rawValue: weight.rawValue + step) else { return }
        setWeight(next)
    }

    // MARK: Pointer, in pixels of the image

    /// How far from a line a click still counts.
    private var reach: CGFloat { viewport.toImage(length: 7) }
    private var gripReach: CGFloat { viewport.toImage(length: 10) }

    /// - Returns: false when nothing took the press and dragging should move the image.
    func pointerDown(at point: CGPoint, clicks: Int = 1) -> Bool {
        guard phase == .ready else { return true }
        if typing != nil {
            finishTyping()
            return true
        }
        if tool == .crop {
            pressCrop(at: point)
            return true
        }
        if let id = document.selectedID, let handle = document.handle(at: point, tolerance: gripReach) {
            interaction = .resizing(id, handle)
            document.beginGesture()
            return true
        }
        if clicks == 2, let hit = document.annotation(at: point, tolerance: reach), document[hit]?.kind == .text {
            startTyping(in: hit)
            return true
        }
        // What was just drawn can be put in its place without changing tools.
        if tool != .select, tool != .text, let selected = document.selected, selected.contains(point, tolerance: reach) {
            interaction = .moving(selected.id, from: point)
            document.beginGesture()
            return true
        }
        if tool == .select || tool == .text {
            let hit = document.annotation(at: point, tolerance: reach)
            if let hit, tool == .select || document[hit]?.kind == .text {
                document.select(hit)
                if document[hit]?.kind == .text, tool == .text {
                    startTyping(in: hit)
                } else {
                    interaction = .moving(hit, from: point)
                    document.beginGesture()
                }
                onRedraw()
                return true
            }
            document.select(nil)
            if tool == .text { typing = TextEditing(id: nil, origin: textOrigin(at: point), text: "", style: style(for: .text)) }
            onRedraw()
            return tool == .text
        }
        guard let kind = tool.kind else { return true }
        interaction = .drawing
        let style = style(for: kind)
        change { $0.beginDrawing(kind, at: point, style: style) }
        return true
    }

    /// - Parameter constrained: Shift.
    func pointerDragged(to point: CGPoint, constrained: Bool = false) {
        switch interaction {
        case nil: break
        case .drawing: change { $0.continueDrawing(to: point, constrained: constrained) }
        case .moving(let id, let start):
            change { $0.move(id, by: CGSize(width: point.x - start.x, height: point.y - start.y)) }
        case .resizing(let id, let handle):
            change { document in
                document.resize(id, dragging: handle, to: point, constrained: constrained)
                AnnotationRenderer.fitText(in: &document)
            }
        case .croppingEdge(let handle, let start):
            let ratio = constrained && start.height > 0 ? start.width / start.height : nil
            setCropDraft(start.resized(
                dragging: handle, to: point, aspectRatio: ratio, minimum: AnnotationDocument.minimumCrop, within: document.baseRect
            ))
        case .movingCrop(let start, let pointer):
            let bounds = document.baseRect
            var rect = start.offsetBy(dx: point.x - pointer.x, dy: point.y - pointer.y)
            rect.origin.x = min(max(bounds.minX, rect.minX), bounds.maxX - rect.width)
            rect.origin.y = min(max(bounds.minY, rect.minY), bounds.maxY - rect.height)
            setCropDraft(rect)
        case .drawingCrop(let anchor):
            setCropDraft(CGRect(origin: anchor, size: .zero).resized(
                dragging: .bottomRight, to: point, aspectRatio: constrained ? 1 : nil,
                minimum: AnnotationDocument.minimumCrop, within: document.baseRect
            ))
        }
    }

    func pointerUp() {
        let wasDrawing = if case .drawing = interaction { true } else { false }
        endInteraction()
        if wasDrawing, !tool.leavesSelected { document.select(nil) }
        onRedraw()
    }

    private func endInteraction() {
        switch interaction {
        case nil: return
        case .drawing: document.endDrawing()
        case .moving, .resizing: document.endGesture()
        case .croppingEdge, .movingCrop, .drawingCrop: break
        }
        interaction = nil
    }

    private func cancelInteraction() -> Bool {
        guard let interaction else { return false }
        self.interaction = nil
        switch interaction {
        case .croppingEdge(_, let start), .movingCrop(let start, _): cropDraft = start
        case .drawingCrop: cropDraft = document.visibleRect
        case .drawing, .moving, .resizing: document.cancelGesture()
        }
        onRedraw()
        return true
    }

    // MARK: Crop

    private func pressCrop(at point: CGPoint) {
        guard let rect = cropDraft else { return }
        if let handle = RectHandle.at(point, of: rect, tolerance: gripReach * 1.4) {
            interaction = .croppingEdge(handle, from: rect)
        } else if rect.contains(point), rect != document.baseRect {
            interaction = .movingCrop(from: rect, pointer: point)
        } else {
            let bounds = document.baseRect
            interaction = .drawingCrop(anchor: CGPoint(
                x: min(max(bounds.minX, point.x), bounds.maxX), y: min(max(bounds.minY, point.y), bounds.maxY)
            ))
        }
    }

    private func setCropDraft(_ rect: CGRect) {
        cropDraft = rect.integral.intersection(document.baseRect)
        onRedraw()
    }

    func applyCrop() {
        guard let draft = cropDraft else { return }
        cropDraft = nil
        interaction = nil
        if draft != document.visibleRect { document.setCrop(draft) }
        leaveCrop()
    }

    func cancelCrop() {
        guard cropDraft != nil else { return }
        cropDraft = nil
        interaction = nil
        leaveCrop()
    }

    func resetCrop() { if cropDraft != nil { setCropDraft(document.baseRect) } }

    private func leaveCrop() {
        tool = toolBeforeCrop
        viewport.show(document.visibleRect)
        onRedraw()
    }

    // MARK: Text

    /// Text goes where the pointer is, with the line centred on it.
    private func textOrigin(at point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: point.y - AnnotationRenderer.textSize("A", style: style(for: .text)).height / 2)
    }

    private func startTyping(in id: UUID) {
        guard let annotation = document[id], let text = Self.text(of: annotation) else { return }
        typing = TextEditing(id: id, origin: annotation.bounds.origin, text: text, style: annotation.style)
        document.select(nil)
        onRedraw()
    }

    func type(_ text: String) {
        guard typing != nil else { return }
        typing?.text = text
        onRedraw()
    }

    func finishTyping() {
        guard let typing else { return }
        self.typing = nil
        var document = document
        Self.write(typing, to: &document)
        self.document = document
        onRedraw()
    }

    private static func write(_ typing: TextEditing, to document: inout AnnotationDocument) {
        if let id = typing.id {
            document.beginGesture()
            document.setText(typing.text, for: id)
            document.setStyle(typing.style, for: id)
            AnnotationRenderer.fitText(in: &document)
            document.endGesture()
            document.select(id)
        } else if let id = document.addText(typing.text, at: typing.origin, style: typing.style) {
            AnnotationRenderer.fitText(in: &document)
            document.select(id)
        }
    }

    /// What is on screen, with the text being typed and the crop being chosen, without ending either.
    var shownDocument: AnnotationDocument {
        var document = document
        if let typing { Self.write(typing, to: &document) }
        if let cropDraft, cropDraft != document.visibleRect { document.setCrop(cropDraft) }
        return document
    }

    func cancelTyping() {
        typing = nil
        onRedraw()
    }

    private static func text(of annotation: Annotation) -> String? {
        if case .text(let text, _) = annotation.shape { text } else { nil }
    }

    // MARK: Selection

    func deleteSelection() { if let id = document.selectedID { change { $0.remove(id) } } }

    func duplicateSelection() {
        guard let id = document.selectedID else { return }
        let step = 12 * scale
        change { $0.duplicate(id, offset: CGSize(width: step, height: step)) }
    }

    enum Order { case forward, backward, front, back }

    func arrange(_ order: Order) {
        guard let id = document.selectedID else { return }
        change {
            switch order {
            case .forward: $0.bringForward(id)
            case .backward: $0.sendBackward(id)
            case .front: $0.bringToFront(id)
            case .back: $0.sendToBack(id)
            }
        }
    }

    var stepNumber: Int? { if case .step(let number, _)? = document.selected?.shape { number } else { nil } }

    var stepCount: Int { document.annotations.count { $0.kind == .step } }

    func setStepNumber(_ number: Int) { if let id = document.selectedID { change { $0.setStepNumber(number, for: id) } } }

    private func nudge(dx: CGFloat, dy: CGFloat) -> Bool {
        if cropDraft != nil {
            guard let rect = cropDraft, rect != document.baseRect else { return true }
            let bounds = document.baseRect
            setCropDraft(CGRect(
                x: min(max(0, rect.minX + dx), bounds.maxX - rect.width), y: min(max(0, rect.minY + dy), bounds.maxY - rect.height),
                width: rect.width, height: rect.height
            ))
            return true
        }
        guard let id = document.selectedID else { return false }
        change { $0.move(id, by: CGSize(width: dx, height: dy)) }
        return true
    }

    // MARK: View

    /// Where the image may go: the tools float below it.
    func place(_ insets: EditorViewport.Insets) {
        self.insets = insets
        viewport.place(insets)
        onRedraw()
    }

    func resize(to size: CGSize) {
        viewport.resize(to: size)
        onRedraw()
    }

    func zoom(by factor: CGFloat, around point: CGPoint? = nil) {
        viewport.zoom(by: factor, around: point)
        onRedraw()
    }

    func pan(by delta: CGSize) {
        viewport.pan(by: delta)
        onRedraw()
    }

    func zoomToFit() {
        viewport.fit()
        onRedraw()
    }

    /// Back and forth between everything and 100% around a point, as a double tap with two fingers does elsewhere.
    func toggleZoom(around point: CGPoint) {
        if viewport.isFitting, viewport.percent < 100 {
            viewport.zoom(to: 1 / viewport.imageScale, around: point)
        } else {
            viewport.fit()
        }
        onRedraw()
    }

    // MARK: Keys

    /// - Returns: false when the key means nothing here and may be of use to someone else.
    func perform(_ command: EditorCommand) -> Bool {
        guard phase == .ready else {
            if command == .close { close() }
            return command == .close
        }
        switch command {
        case .tool(let tool): choose(tool)
        case .color(let index):
            if styledKind?.hasColor == true, EditorPalette.colors.indices.contains(index) { setColor(EditorPalette.colors[index]) }
        case .thinner: shiftWeight(by: -1)
        case .thicker: shiftWeight(by: 1)
        case .toggleFill: toggleFill()
        case .delete: deleteSelection()
        case .duplicate: duplicateSelection()
        case .bringForward, .sendBackward:
            // Without a mark to move, ⌘[ is the way back.
            guard document.selectedID != nil else { return false }
            arrange(command == .bringForward ? .forward : .backward)
        case .bringToFront: arrange(.front)
        case .sendToBack: arrange(.back)
        case .nudge(let dx, let dy): return nudge(dx: dx, dy: dy)
        case .undo: undo()
        case .redo: redo()
        case .copy: run { await $0.copy() }
        case .save: run { await $0.save() }
        case .saveCopy: run { await $0.saveCopy() }
        case .zoomIn: zoom(by: 1.25)
        case .zoomOut: zoom(by: 0.8)
        case .zoomToFit: zoomToFit()
        case .confirm: return confirm()
        case .escape: return escape()
        case .close: close()
        }
        return true
    }

    private func confirm() -> Bool {
        if cropDraft != nil {
            applyCrop()
            return true
        }
        guard let selected = document.selected, selected.kind == .text else { return false }
        startTyping(in: selected.id)
        return true
    }

    /// One step back at a time: what is being done, the text on show, the selection. The next one is of the panel.
    private func escape() -> Bool {
        if typing != nil {
            finishTyping()
            return true
        }
        if cancelInteraction() { return true }
        if text != nil {
            text = nil
            return true
        }
        if cropDraft != nil {
            cancelCrop()
            return true
        }
        if document.selectedID != nil {
            document.select(nil)
            onRedraw()
            return true
        }
        return false
    }

    func run(_ body: @escaping (AnnotationEditorModel) async -> Void) {
        Task { [weak self] in if let self { await body(self) } }
    }
}
