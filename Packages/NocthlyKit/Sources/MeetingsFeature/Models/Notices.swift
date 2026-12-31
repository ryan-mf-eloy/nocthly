import NocthlyCore
import NocthlyDesign

extension NToastItem {
    static func done(_ message: String, symbol: String = "checkmark") -> NToastItem {
        NToastItem(message, symbol: symbol)
    }

    static func failure(_ message: String) -> NToastItem {
        NToastItem(message, symbol: "exclamationmark.triangle", duration: 6)
    }

    /// Something failed for lack of a permission, and the button fixes it.
    static func missing(_ message: String, button: String, fix: @escaping @MainActor () async -> Void) -> NToastItem {
        NToastItem(message, symbol: "exclamationmark.triangle", actionTitle: button, duration: 8) {
            Task { await fix() }
        }
    }
}
