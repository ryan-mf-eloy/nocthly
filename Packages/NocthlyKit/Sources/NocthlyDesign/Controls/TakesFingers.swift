import AppKit

/// A view of AppKit that zooms with a pinch and moves with two fingers, such as a picture being edited. The gestures
/// of the panel leave it alone.
@MainActor
public protocol TakesFingers: NSView {
    /// Whether there is more to see than what fits, so that two fingers move it. When there is not, they go to the
    /// panel as anywhere else.
    var movesWithFingers: Bool { get }
}
