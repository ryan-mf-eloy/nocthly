import AppKit

/// Watches the pointer, the keyboard and what is scrolled, and only while the notch needs them.
final class EventMonitors {
    enum Scope: Equatable { case none, pointer, pointerAndKeys }

    /// Events of this app. Return `nil` to consume one.
    var onLocal: ((NSEvent) -> NSEvent?)?
    /// Events of other apps. They can be seen, not changed.
    var onGlobal: ((NSEvent) -> Void)?
    /// Something is scrolled in another app.
    var onGlobalScroll: ((NSEvent) -> Void)?

    private(set) var scope = Scope.none
    private var tokens: [Any] = []
    private var scrollToken: Any?
    var watchesScrolling: Bool { scrollToken != nil }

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

    /// Hears when something is scrolled in other apps. Until then it costs nothing, and like the pointer it needs no
    /// permission.
    func watchScrolling(_ isOn: Bool) {
        guard isOn != watchesScrolling else { return }
        if let scrollToken { NSEvent.removeMonitor(scrollToken) }
        scrollToken = isOn ? NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.onGlobalScroll?(event)
        } : nil
    }
}
