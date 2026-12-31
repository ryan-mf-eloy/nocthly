import AppKit
import SwiftUI

extension View {
    /// Stops the right-click menu of text. It is an `NSMenu`, a separate window that screen sharing would show.
    /// `MarkdownView` and the text fields already do it; selectable text of your own needs it.
    public func suppressesSystemMenu() -> some View {
        background { SystemMenuGuard() }
    }
}

private struct SystemMenuGuard: NSViewRepresentable {
    func makeNSView(context: Context) -> MenuGuardView { MenuGuardView() }
    func updateNSView(_ view: MenuGuardView, context: Context) {}
    static func dismantleNSView(_ view: MenuGuardView, coordinator: Void) { view.stop() }
}

/// Sits behind the text and swallows right clicks over its area before they reach it.
private final class MenuGuardView: NSView {
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            self?.opensMenu(event) == true ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func opensMenu(_ event: NSEvent) -> Bool {
        guard event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return false }
        guard let window, event.window === window else { return false }
        return bounds.contains(convert(event.locationInWindow, from: nil))
    }
}
