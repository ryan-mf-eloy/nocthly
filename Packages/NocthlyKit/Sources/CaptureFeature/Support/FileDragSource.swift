import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The button of a header that is not clicked but dragged, out of the panel and into another app.
struct DragHandle: View {
    let label: String
    let file: () async -> URL?
    @State private var isHovered = false

    var body: some View {
        Image(systemName: "hand.draw").font(NTheme.Fonts.symbol(13.5))
            .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
            .background(NTheme.textPrimary.opacity(isHovered ? 0.08 : 0), in: Circle())
            .accessibilityHidden(true)
            .overlay { FileDragSource(label: label, file: file) }
            .onHover { isHovered = $0 }
            .animation(NMotion.hover, value: isHovered)
            .nTooltip(L("Arraste para outro app", "Drag into another app"))
    }
}

/// Covers a label and lets the person drag a file out of it, to any app that takes files.
///
/// The file may have to be made first. It is prepared as soon as the pointer comes near, so that it is
/// there by the time the drag begins.
struct FileDragSource: NSViewRepresentable {
    let label: String
    let file: () async -> URL?

    func makeNSView(context: Context) -> FileDragView { FileDragView() }

    func updateNSView(_ view: FileDragView, context: Context) {
        view.file = file
        view.setAccessibilityLabel(label)
    }

    static func dismantleNSView(_ view: FileDragView, coordinator: Void) { view.forget() }
}

final class FileDragView: NSView, NSDraggingSource {
    var file: () async -> URL? = { nil }
    private var url: URL?
    private var preparing: Task<Void, Never>?
    private var press: NSEvent?
    private var isDragging = false
    private var pointerArea: NSTrackingArea?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityHelp(L("Arraste com o ponteiro até outro app", "Drag it with the pointer into another app"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func forget() {
        preparing?.cancel()
        preparing = nil
        url = nil
        press = nil
    }

    private func prepare() {
        preparing?.cancel()
        url = nil
        preparing = Task { [weak self, file] in
            let url = await file()
            guard let self, !Task.isCancelled else { return }
            self.url = url
            preparing = nil
            // The person was faster and is still holding the button.
            if press != nil, isDragging, NSEvent.pressedMouseButtons & 1 == 1 { begin() }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.openHand.set()
        if press == nil { prepare() }
    }

    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    override func mouseDown(with event: NSEvent) {
        press = event
        isDragging = false
        // What is dragged is what is on screen now, not when the pointer arrived. An unchanged file is ready at once.
        if preparing == nil { prepare() }
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, !isDragging else { return }
        let moved = hypot(event.locationInWindow.x - press.locationInWindow.x, event.locationInWindow.y - press.locationInWindow.y)
        guard moved > 3 else { return }
        isDragging = true
        if url != nil { begin() }
    }

    override func mouseUp(with event: NSEvent) {
        press = nil
        isDragging = false
        NSCursor.openHand.set()
    }

    private func begin() {
        guard let press, let url else { return }
        self.press = nil
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = convert(press.locationInWindow, from: nil)
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        item.setDraggingFrame(CGRect(x: point.x - 32, y: point.y - 32, width: 64, height: 64), contents: icon)
        _ = beginDraggingSession(with: [item], event: press, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { isDragging = false }
}
