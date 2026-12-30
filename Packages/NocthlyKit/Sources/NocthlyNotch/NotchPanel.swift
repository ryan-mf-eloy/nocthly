import AppKit
import SwiftUI

/// Borderless panel that floats over the menu bar and takes keystrokes without activating the app.
public final class NotchPanel: NSPanel {
    /// - Parameter hiddenFromCapture: fixed for the lifetime of the panel. macOS has bugs when
    ///   `sharingType` changes on a live window, so a different value needs a new panel.
    public init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        sharingType = hiddenFromCapture ? .none : .readOnly
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}
