import AppKit
import CaptureFeature
import NocthlyCapture
import NocthlyNotch
import SwiftUI

/// The windows of a capture, made by the same factory as the notch so that they hide with it.
final class ShellCaptureStage: CaptureStage {
    /// The person closed the editor with its own close button.
    var onEditorClosed: (UUID) -> Void = { _ in }

    private let factory: StealthWindowFactory
    private let currentScreen: () -> NSScreen?
    private var overlays: [StealthWindow] = []
    private var editors: [UUID: StealthWindow] = [:]
    /// Everything is hidden, also what opens in the meantime.
    private var isHidden = false

    init(factory: StealthWindowFactory, currentScreen: @escaping () -> NSScreen?) {
        self.factory = factory
        self.currentScreen = currentScreen
    }

    func showOverlays(_ content: @escaping (CaptureDisplay) -> AnyView) {
        hideOverlays()
        overlays = factory.makeOverlays { screen in
            if let display = CaptureDisplay(screen: screen) { content(display) }
        }
        let pointer = NSEvent.mouseLocation
        let front = overlays.first { NSMouseInRect(pointer, $0.panel.frame, false) } ?? overlays.first
        for window in overlays where window !== front { window.show() }
        front?.show(takingKeyboard: true)
    }

    func hideOverlays() {
        for window in overlays { window.close() }
        overlays = []
    }

    func openEditor(_ window: CaptureEditorWindow) {
        if let open = editors[window.id] {
            if !isHidden { open.show(takingKeyboard: true) }
            return
        }
        guard let screen = currentScreen() ?? NSScreen.main else { return }
        let editor = factory.makeEditor(size: window.size, minSize: window.minSize, on: screen, title: window.title)
        editor.setContent(window.content)
        editor.onClose = { [weak self] in
            self?.editors[window.id] = nil
            self?.onEditorClosed(window.id)
        }
        editors[window.id] = editor
        if !isHidden { editor.show(takingKeyboard: true) }
    }

    func closeEditor(_ id: UUID) { editors.removeValue(forKey: id)?.close() }

    /// For the panic shortcut. What was being edited is still there when the person opens Nocthly again.
    func setHidden(_ isHidden: Bool) {
        // Showing an editor brings it to the front and to this Space, so only one that was hidden is shown.
        guard isHidden != self.isHidden else { return }
        self.isHidden = isHidden
        if isHidden { for editor in editors.values { editor.hide() } } else { bringEditorsToFront() }
    }

    func bringEditorsToFront() {
        for editor in editors.values { editor.show() }
    }
}
