import NocthlyCore
import NocthlyDesign

/// A toast that may hold something back: what it announces only becomes final when it leaves.
struct Notice {
    let item: NToastItem
    var undo: (@MainActor () -> Void)?
    var onLeave: (@MainActor () -> Void)?

    static func done(_ message: String, symbol: String = "checkmark") -> Notice {
        Notice(item: NToastItem(message, symbol: symbol))
    }

    static func failure(_ message: String) -> Notice {
        Notice(item: NToastItem(message, symbol: "exclamationmark.triangle", duration: 6))
    }

    /// Something failed for lack of a permission, and the button fixes it.
    static func missing(_ message: String, button: String, fix: @escaping @MainActor () async -> Void) -> Notice {
        Notice(item: NToastItem(message, symbol: "exclamationmark.triangle", actionTitle: button, duration: 8) {
            Task { await fix() }
        })
    }

    /// What happened leaves something for the person to do, and the button does it.
    static func next(_ message: String, symbol: String, button: String, action: @escaping @MainActor () -> Void) -> Notice {
        Notice(item: NToastItem(message, symbol: symbol, actionTitle: button, duration: 8, action: action))
    }

    /// Something was taken away. It comes back with the button and is gone for good when the toast leaves.
    static func undoable(
        _ message: String, symbol: String, undo: @escaping @MainActor () -> Void, onLeave: (@MainActor () -> Void)? = nil
    ) -> Notice {
        Notice(item: NToastItem(message, symbol: symbol, duration: 6, action: undo), undo: undo, onLeave: onLeave)
    }
}
