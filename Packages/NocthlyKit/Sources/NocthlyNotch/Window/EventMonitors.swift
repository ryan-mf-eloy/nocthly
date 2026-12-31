import AppKit

/// Watches the pointer and the keyboard, and only while the notch needs them.
final class EventMonitors {
    enum Scope: Equatable { case none, pointer, pointerAndKeys }

    /// Events of this app. Return `nil` to consume one.
    var onLocal: ((NSEvent) -> NSEvent?)?
    /// Events of other apps. They can be seen, not changed.
    var onGlobal: ((NSEvent) -> Void)?

    private(set) var scope = Scope.none
    private var tokens: [Any] = []

    private static let pointer: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .leftMouseUp, .rightMouseUp, .otherMouseUp,
    ]

    func watch(_ scope: Scope) {
        guard scope != self.scope else { return }
        for token in tokens { NSEvent.removeMonitor(token) }
        tokens = []
        self.scope = scope
        guard scope != .none else { return }

        let own = Self.pointer.union([.scrollWheel, .magnify])
        let local = scope == .pointerAndKeys ? own.union(.keyDown) : own
        tokens = [
            NSEvent.addLocalMonitorForEvents(matching: local) { [weak self] event in
                guard let handler = self?.onLocal else { return event }
                return handler(event)
            },
            // Pointer events need no permission. Keys of other apps would, and are never watched.
            NSEvent.addGlobalMonitorForEvents(matching: Self.pointer) { [weak self] event in
                self?.onGlobal?(event)
            },
        ].compactMap { $0 }
    }
}
