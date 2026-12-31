import AppKit

/// A view that wants every key while it has the focus, Esc and the panel's own shortcuts included.
@MainActor
public protocol TakesEveryKey: NSResponder {}
