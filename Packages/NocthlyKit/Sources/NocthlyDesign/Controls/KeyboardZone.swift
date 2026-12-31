import AppKit
import SwiftUI

// The panel never takes the keyboard from the app in front by itself. It gets it when the person clicks a place to
// write, and these marks tell the window where those places are.

extension View {
    /// A click here means the person wants to write, or press keys. Every text control of the design system has it.
    /// - Parameter takes: `false` covers the places below, e.g. for a menu that floats over a field.
    public func keyboardZone(_ takes: Bool = true) -> some View {
        background { KeyboardZone(takes: takes).accessibilityHidden(true) }
    }
}

private struct KeyboardZone: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let takes: Bool

    func makeNSView(context: Context) -> KeyboardZoneView { KeyboardZoneView() }
    func updateNSView(_ view: KeyboardZoneView, context: Context) { view.takes = takes && isEnabled }
}

/// Only says where it is. Clicks go through it.
final class KeyboardZoneView: NSView {
    var takes = true
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A view of AppKit in which any click may be the start of typing, such as a page of the web.
@MainActor
public protocol TakesKeyboard: NSView {}

/// A text in which some clicks are not the start of typing, such as those on a tick or a link.
@MainActor
public protocol ChoosesKeyboard: NSView {
    /// - Parameter point: in the coordinates of the window.
    func takesKeyboard(at point: NSPoint) -> Bool
}

extension NSView {
    /// Whether a click at a point of the window, over this view, asks for the keyboard. What is drawn on top decides.
    public func wantsKeyboard(at point: NSPoint) -> Bool { keyboardZone(at: point) ?? false }

    private func keyboardZone(at point: NSPoint) -> Bool? {
        guard !isHidden, alphaValue > 0 else { return nil }
        for view in subviews.reversed() {
            if let zone = view.keyboardZone(at: point) { return zone }
        }
        // `visibleRect` leaves out what was scrolled under the edge of a list, but goes past the bounds in a view that does not clip.
        let local = convert(point, from: nil)
        guard bounds.contains(local), visibleRect.contains(local) else { return nil }
        if let zone = self as? KeyboardZoneView { return zone.takes }
        if self is any TakesKeyboard { return true }
        if let view = self as? any ChoosesKeyboard { return view.takesKeyboard(at: point) }
        if let text = self as? NSText { return text.isEditable ? true : nil }
        if let field = self as? NSTextField { return field.isEditable ? true : nil }
        return nil
    }
}

private nonisolated struct HasKeyboardKey: EnvironmentKey {
    static let defaultValue = true
}

private nonisolated struct ReturnKeyboardKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private nonisolated struct WritingTurnKey: EnvironmentKey {
    static let defaultValue = 0
}

nonisolated extension EnvironmentValues {
    /// Gives the keyboard back to the app in front, once what was being written or pressed is done.
    public var nReturnKeyboard: @MainActor @Sendable () -> Void {
        get { self[ReturnKeyboardKey.self] }
        set { self[ReturnKeyboardKey.self] = newValue }
    }

    /// Changes every time the panel is opened to be written in. Fields with `autofocus` take the focus then.
    public var nWritingTurn: Int {
        get { self[WritingTurnKey.self] }
        set { self[WritingTurnKey.self] = newValue }
    }

    /// Whether what is typed reaches this window. A field that has the focus of a window without the keyboard is at
    /// rest, and must not look as if it were listening.
    public var nHasKeyboard: Bool {
        get { self[HasKeyboardKey.self] }
        set { self[HasKeyboardKey.self] = newValue }
    }
}
