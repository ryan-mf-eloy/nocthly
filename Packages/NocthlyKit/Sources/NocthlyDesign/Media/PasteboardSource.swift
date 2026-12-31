import AppKit

extension NSPasteboard {
    /// Replaces what is on the clipboard, and says that it was this app: the one in front is another, and a history of copies
    /// would name it.
    public func write(_ write: (NSPasteboard) -> Void) {
        clearContents()
        write(self)
        if let id = Bundle.main.bundleIdentifier { setString(id, forType: PasteboardType("org.nspasteboard.source")) }
    }
}
