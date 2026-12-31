import AppKit
import Foundation

/// What can be said about the clipboard before anything is pasted.
nonisolated enum ClipboardOffer: Equatable {
    case text(String)
    /// There is text, but macOS would ask before letting it be read.
    case unread
}

/// The clipboard, looked at only after the person goes to a field.
protocol ClipboardReading {
    func offer() -> ClipboardOffer?
    /// For a click on "Paste". macOS may ask the person first.
    func text() -> String?
}

struct SystemClipboard: ClipboardReading {
    func offer() -> ClipboardOffer? {
        let board = NSPasteboard.general
        guard board.types?.contains(.string) == true, board.accessBehavior != .alwaysDeny else { return nil }
        // Anything else puts a question of the system on the screen, just because a field was clicked.
        guard board.accessBehavior == .alwaysAllow else { return .unread }
        return text().map(ClipboardOffer.text)
    }

    func text() -> String? {
        NSPasteboard.general.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 }
    }
}
