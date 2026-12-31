import AppKit
import NocthlyCapture
import NocthlyCore
import SwiftUI

/// Receives pointer and keys for one display.
struct PickerSurface: NSViewRepresentable {
    let model: RegionPickerModel
    let display: CaptureDisplay

    func makeNSView(context: Context) -> PickerSurfaceView { PickerSurfaceView(model: model, display: display) }
    func updateNSView(_ view: PickerSurfaceView, context: Context) {}
}

final class PickerSurfaceView: NSView {
    private let model: RegionPickerModel
    private let display: CaptureDisplay
    private var pointerArea: NSTrackingArea?

    init(model: RegionPickerModel, display: CaptureDisplay) {
        self.model = model
        self.display = display
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("Escolha o que capturar", "Choose what to capture"))
        setAccessibilityHelp(L(
            "Return cria uma área no meio da tela. As setas movem, Opção com as setas muda o tamanho, Return confirma e Esc cancela.",
            "Return makes an area in the middle of the screen. The arrows move it, Option with the arrows resizes it, Return confirms and Esc cancels."
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil
        )
        addTrackingArea(area)
        pointerArea = area
    }

    // MARK: Pointer

    override func mouseEntered(with event: NSEvent) { send(.moved, event) }
    override func mouseMoved(with event: NSEvent) { send(.moved, event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        send(.down, event)
    }

    override func mouseDragged(with event: NSEvent) { send(.dragged, event) }
    override func mouseUp(with event: NSEvent) { send(.up, event) }
    /// The other button changes its mind, as it does in the system's own tool.
    override func rightMouseDown(with event: NSEvent) { model.press(.cancel) }

    private func send(_ phase: RegionPickerModel.PointerPhase, _ event: NSEvent) {
        let point = display.global(convert(event.locationInWindow, from: nil))
        model.pointer(
            phase, at: point, modifiers: Self.modifiers(event), keepsArea: event.modifierFlags.contains(.option)
        )
        cursor(at: point).set()
    }

    private func cursor(at point: CGPoint) -> NSCursor {
        guard model.step == .choosing, !model.isPointerOnBar else { return .arrow }
        switch model.mode {
        case .window, .screen: return .pointingHand
        case .area: break
        }
        guard model.isAdjusting, !model.selection.isDragging else { return .crosshair }
        return switch model.selection.hit(at: point) {
        case .handle(let handle): .resizing(handle)
        case .inside: .openHand
        case .outside: .crosshair
        }
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard let key = PickerKey(KeyInput(event)) else { return }
        model.press(key, isRepeat: event.isARepeat)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == KeyInput.Code.space { model.releaseSpace() }
    }

    override func flagsChanged(with event: NSEvent) { model.modifiersChanged(Self.modifiers(event)) }

    private static func modifiers(_ event: NSEvent) -> RegionSelection.Modifiers {
        var modifiers: RegionSelection.Modifiers = []
        if event.modifierFlags.contains(.shift) { modifiers.insert(.keepsAspect) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.ignoresSnapping) }
        return modifiers
    }
}
