import AppKit
import KeyboardShortcuts
import NocthlyDesign
import SwiftUI

/// Takes the whole keyboard while a shortcut is being recorded. Sits behind the recorder and is never clicked.
struct KeyCatcher: NSViewRepresentable {
    let model: ShortcutRecorderModel
    let isListening: Bool

    func makeNSView(context: Context) -> KeyCatcherView { KeyCatcherView(model: model) }

    func updateNSView(_ view: KeyCatcherView, context: Context) { view.setListening(isListening) }

    static func dismantleNSView(_ view: KeyCatcherView, coordinator: Void) {
        view.setListening(false)
        view.model.stop()
    }
}

/// Being the first responder tells the notch to leave every key alone, Esc and the tab shortcuts included.
/// The keys themselves are read before the window sees them, or ⌘ combinations would reach other controls first.
final class KeyCatcherView: NSView, TakesEveryKey {
    let model: ShortcutRecorderModel
    private var isListening = false
    private var monitor: Any?
    private var observer: (any NSObjectProtocol)?

    init(model: ShortcutRecorderModel) {
        self.model = model
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { isListening }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func resignFirstResponder() -> Bool {
        model.stop()
        return super.resignFirstResponder()
    }

    /// Without this a key that slips through would beep.
    override func keyDown(with event: NSEvent) {}

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, isListening else { return }
        setListening(false)
        model.stop()
    }

    func setListening(_ listens: Bool) {
        guard listens != isListening else { return }
        isListening = listens
        if listens { listen() } else { ignore() }
    }

    private func listen() {
        if model.isFrozen { return }
        guard let window, window.isKeyWindow, window.makeFirstResponder(self) else {
            // No keys would ever arrive. Not now: SwiftUI is in the middle of an update.
            Task { [model] in model.stop() }
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }
        // Global shortcuts are off meanwhile, and nobody would turn them on again.
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.stop() }
        }
    }

    private func ignore() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil
        observer = nil
        if let window, window.firstResponder === self { window.makeFirstResponder(nil) }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .flagsChanged:
            model.hold(event.modifierFlags)
            return event
        case .keyDown:
            guard event.window === window else { return event }
            if event.isARepeat { return nil }
            let press = ShortcutPress(KeyboardShortcuts.Key(rawValue: Int(event.keyCode)), event.modifierFlags)
            return model.press(press) ? nil : event
        default:
            let isInside = event.window === window && bounds.contains(convert(event.locationInWindow, from: nil))
            if !isInside { model.stop() }
            return event
        }
    }
}
