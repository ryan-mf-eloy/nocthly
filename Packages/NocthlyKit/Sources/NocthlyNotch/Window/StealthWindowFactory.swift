import AppKit
import NocthlyDesign
import SwiftUI

// The only file of the project that may create or subclass NSWindow and NSPanel. SourceScanTests enforces it.

/// Base of every window of the app: can have the keyboard without activating the app, so the app behind
/// stays active, and never lets AppKit move or animate it.
public class StealthPanel: NSPanel {
    /// Whether the panel may become the key window. The notch only may while the keyboard is lent to it: a click must
    /// not steal the keyboard from the app behind.
    public var acceptsKey = false
    /// Called before a click in a place to write reaches it, in a panel that may not become key.
    var onKeyboardNeeded: (() -> Void)?

    /// - Parameter hiddenFromCapture: fixed for the lifetime of the panel. macOS has bugs when
    ///   `sharingType` changes on a live window, so a different value needs a new panel.
    init(frame: CGRect, styleMask: NSWindow.StyleMask, hiddenFromCapture: Bool) {
        // `.nonactivatingPanel` only works when it is given here: added later, the window server ignores it.
        super.init(
            contentRect: frame, styleMask: styleMask.union(.nonactivatingPanel), backing: .buffered, defer: false
        )
        sharingType = hiddenFromCapture ? .none : .readOnly
        appearance = NSAppearance(named: .darkAqua)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isRestorable = false
        animationBehavior = .none
        tabbingMode = .disallowed
    }

    /// What AppKit or WebKit hang on the panel by themselves, such as a list of suggestions, hides with it.
    public override func addChildWindow(_ childWin: NSWindow, ordered place: NSWindow.OrderingMode) {
        childWin.sharingType = sharingType
        super.addChildWindow(childWin, ordered: place)
    }

    public override var canBecomeKey: Bool { acceptsKey }
    public override var canBecomeMain: Bool { false }

    /// Set when Esc went through every view and none of them used it.
    private var isEscapeUnused = false

    /// Menu bar and housing are ours to cover.
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    public override func sendEvent(_ event: NSEvent) {
        // AppKit spends the first click in a panel that is not key on focusing it, and text views ignore
        // that click. Focusing beforehand makes every first click count.
        if event.type == .leftMouseDown, !isKeyWindow {
            if !acceptsKey, contentView?.wantsKeyboard(at: event.locationInWindow) == true { onKeyboardNeeded?() }
            if acceptsKey, !isKeyWindow { makeKey() }
        }
        super.sendEvent(event)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown else { return false }
        let modifiers = KeyModifiers(event.modifierFlags)
        // `characters` is Latin with Command held, even on a Cyrillic or Greek layout. With Option it is a symbol.
        guard let command = EditingCommand(characters: event.characters, modifiers: modifiers)
            ?? EditingCommand(characters: event.charactersIgnoringModifiers, modifiers: modifiers) else { return false }
        return perform(command)
    }

    /// Lets the views use Esc first, to close a menu or clear a search.
    /// - Returns: whether one of them did.
    func offerEscape(_ event: NSEvent) -> Bool {
        isEscapeUnused = false
        // Buttons with `.keyboardShortcut(.cancelAction)`.
        if contentView?.performKeyEquivalent(with: event) == true { return true }
        // Everything else, starting at the focused view.
        sendEvent(event)
        return !isEscapeUnused
    }

    func escapeWasNotUsed() { isEscapeUnused = true }

    /// The window is the last to be asked, so a key that gets here was not used by any view.
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == NotchKeyCommand.escapeKey { escapeWasNotUsed() } else { super.keyDown(with: event) }
    }

    /// Without this Esc closes a panel that has a close button, and the annotations of a capture with it.
    public override func cancelOperation(_ sender: Any?) { escapeWasNotUsed() }

    /// The key for context menus, which goes from the focused view to the window and then to the app. The app
    /// answers with an `NSMenu`, a window of the system that captures show.
    public override func contextMenuKeyDown(_ event: NSEvent) {}

    private func perform(_ command: EditingCommand) -> Bool {
        guard let responder = firstResponder else { return false }
        switch command {
        case .cut: return responder.tryToPerform(#selector(NSText.cut(_:)), with: self)
        case .copy: return responder.tryToPerform(#selector(NSText.copy(_:)), with: self)
        case .paste: return responder.tryToPerform(#selector(NSText.paste(_:)), with: self)
        case .pasteAsPlainText:
            return responder.tryToPerform(#selector(NSTextView.pasteAsPlainText(_:)), with: self)
        case .selectAll: return responder.tryToPerform(#selector(NSText.selectAll(_:)), with: self)
        case .undo:
            guard let manager = responder.undoManager, manager.canUndo else { return false }
            manager.undo()
        case .redo:
            guard let manager = responder.undoManager, manager.canRedo else { return false }
            manager.redo()
        }
        return true
    }
}

/// Transparent panel over the menu bar in which the notch is drawn.
public final class NotchPanel: StealthPanel {
    public init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(frame: frame, styleMask: .borderless, hiddenFromCapture: hiddenFromCapture)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
    }
}

/// As large as the camera housing and exactly over it, to notice two fingers there while the notch is closed. The panel
/// itself cannot: it reaches over the menus, and takes the pointer everywhere or nowhere. Nothing is drawn here.
final class PullPanel: StealthPanel {
    init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(frame: frame, styleMask: .borderless, hiddenFromCapture: hiddenFromCapture)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        // Set explicitly: otherwise what happens on fully transparent pixels falls through to the menu bar.
        ignoresMouseEvents = false
        // Movements over it are of no use, and each would wake the app.
        acceptsMouseMovedEvents = false
    }
}

/// Covers one screen, menu bar and notch included, to select what to capture.
public final class OverlayPanel: StealthPanel {
    init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(frame: frame, styleMask: .borderless, hiddenFromCapture: hiddenFromCapture)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        // Set explicitly: otherwise clicks on fully transparent pixels fall through to the app behind.
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        acceptsKey = true
    }
}

/// Resizable floating window for editing a capture.
public final class EditorPanel: StealthPanel {
    init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(
            frame: frame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            hiddenFromCapture: hiddenFromCapture
        )
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        backgroundColor = .black
        acceptsMouseMovedEvents = true
        acceptsKey = true
    }
}

/// Stands beside a window of another app and never takes the keyboard. Clicks where nothing is drawn go through it.
public final class GuidePanel: StealthPanel {
    init(frame: CGRect, hiddenFromCapture: Bool) {
        super.init(frame: frame, styleMask: .borderless, hiddenFromCapture: hiddenFromCapture)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        // The content draws its own, which goes with it while it grows.
        hasShadow = false
        isMovable = false
        acceptsMouseMovedEvents = true
    }
}

/// Takes the keyboard away from another panel and leaves with it, so it goes back to the app in front. AppKit has no
/// call for that, and hiding the panel that has it would make it blink.
final class KeyboardReturnPanel: StealthPanel {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 1, height: 1), styleMask: .borderless, hiddenFromCapture: true)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        acceptsKey = true
    }

    func pass() {
        orderFrontRegardless()
        makeKey()
        orderOut(nil)
    }
}

/// Coloured square the self-test looks for in a capture.
final class ProbePanel: StealthPanel {
    init(frame: CGRect, color: ProbeColor, above other: ProbePanel?, hiddenFromCapture: Bool) {
        super.init(frame: frame, styleMask: .borderless, hiddenFromCapture: hiddenFromCapture)
        level = NSWindow.Level(rawValue: (other?.level ?? .screenSaver).rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = NSColor(
            srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255,
            blue: CGFloat(color.blue) / 255, alpha: 1
        )
        hasShadow = false
        ignoresMouseEvents = true
    }
}

/// SwiftUI root for the windows of the app.
final class StealthHostingView<Content: View>: NSHostingView<Content> {
    private var pointerArea: NSTrackingArea?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        // The window decides the size. Without this the content could resize it in the middle of a spring.
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Pointer movement is otherwise only reported to the key window, and a notice is never key.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea, trackingAreas.contains(pointerArea) { return }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil
        )
        addTrackingArea(area)
        pointerArea = area
    }
}

/// A window that outlives its panel: when the capture setting changes, the panel is replaced and the
/// content, position and focus move to the new one.
public final class StealthWindow: NSObject, NSWindowDelegate {
    public private(set) var panel: StealthPanel
    /// Called after the panel was replaced, to reapply anything set on it directly.
    public var onReplace: (() -> Void)?
    /// Called when another window took the keyboard.
    public var onKeyboardLost: (() -> Void)?
    /// Called when the person closes the window. Not called by `close()`.
    public var onClose: (() -> Void)?

    private let makePanel: (CGRect, Bool) -> StealthPanel
    private weak var factory: StealthWindowFactory?

    init(frame: CGRect, factory: StealthWindowFactory, makePanel: @escaping (CGRect, Bool) -> StealthPanel) {
        self.makePanel = makePanel
        self.factory = factory
        panel = makePanel(frame, factory.hidesFromCapture)
        super.init()
        panel.delegate = self
    }

    public func setContent(_ content: some View) {
        let host = StealthHostingView(rootView: content)
        // The camera housing is a safe area to AppKit, and it is precisely where the notch is drawn. Only the
        // editor has a title bar its content should stay clear of.
        host.safeAreaRegions = panel is EditorPanel ? .all : []
        host.frame = CGRect(origin: .zero, size: panel.contentRect(forFrameRect: panel.frame).size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        // Evaluates the views now, so the first animation has a state to start from.
        host.layoutSubtreeIfNeeded()
    }

    /// - Parameter takingKeyboard: makes it the key window. The app behind stays active.
    public func show(takingKeyboard: Bool = false) {
        panel.orderFrontRegardless()
        if takingKeyboard { panel.makeKey() }
    }

    public func hide() { panel.orderOut(nil) }

    public func close() {
        discard(panel)
        factory?.forget(self)
    }

    fileprivate func replacePanel(hiddenFromCapture: Bool) {
        let old = panel
        let new = makePanel(old.frame, hiddenFromCapture)
        new.setFrame(old.frame, display: false)
        new.title = old.title
        new.minSize = old.minSize
        new.acceptsKey = old.acceptsKey
        new.onKeyboardNeeded = old.onKeyboardNeeded
        new.ignoresMouseEvents = old.ignoresMouseEvents
        let content = old.contentView
        old.contentView = nil
        new.contentView = content
        // The keyboard goes from one to the other, and nobody lost it.
        old.delegate = nil
        new.delegate = self
        panel = new
        if old.isVisible {
            new.orderFrontRegardless()
            if old.isKeyWindow { new.makeKey() }
        }
        discard(old)
        onReplace?()
    }

    private func discard(_ panel: StealthPanel) {
        panel.delegate = nil
        panel.orderOut(nil)
        panel.close()
    }

    public func windowDidResignKey(_ notification: Notification) { onKeyboardLost?() }

    public func windowWillClose(_ notification: Notification) {
        factory?.forget(self)
        onClose?()
    }
}

/// Creates every window of the app. `sharingType` is decided here, before the window is shown, and a
/// change of the setting rebuilds the live windows instead of touching them.
public final class StealthWindowFactory {
    public private(set) var hidesFromCapture: Bool
    /// Windows created and not closed yet. The factory keeps them alive.
    private(set) var live: [StealthWindow] = []

    public init(hidesFromCapture: Bool) { self.hidesFromCapture = hidesFromCapture }

    public func setHidesFromCapture(_ hidden: Bool) {
        guard hidden != hidesFromCapture else { return }
        hidesFromCapture = hidden
        for window in live { window.replacePanel(hiddenFromCapture: hidden) }
    }

    public func makeNotchWindow(frame: CGRect) -> StealthWindow {
        register(StealthWindow(frame: frame, factory: self) { NotchPanel(frame: $0, hiddenFromCapture: $1) })
    }

    /// Over the camera housing. See `PullPanel`.
    func makePullWindow(frame: CGRect, content: PullArea) -> StealthWindow {
        let window = register(StealthWindow(frame: frame, factory: self) { PullPanel(frame: $0, hiddenFromCapture: $1) })
        window.panel.contentView = content
        return window
    }

    /// One window per screen, covering all of it. Show them with `show(takingKeyboard:)`, giving the
    /// keyboard to the one under the pointer, and close them all if the screens change.
    public func makeOverlays<Content: View>(@ViewBuilder content: (NSScreen) -> Content) -> [StealthWindow] {
        NSScreen.screens.map { screen in
            let window = register(StealthWindow(frame: screen.frame, factory: self) {
                OverlayPanel(frame: $0, hiddenFromCapture: $1)
            })
            window.setContent(content(screen))
            return window
        }
    }

    /// Floating window centred on a screen, never larger than its visible area.
    public func makeEditor(size: CGSize, minSize: CGSize, on screen: NSScreen, title: String) -> StealthWindow {
        let area = screen.visibleFrame.insetBy(dx: 24, dy: 24)
        let fitted = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let frame = CGRect(
            x: (area.midX - fitted.width / 2).rounded(), y: (area.midY - fitted.height / 2).rounded(),
            width: fitted.width, height: fitted.height
        )
        let window = register(StealthWindow(frame: frame, factory: self) {
            EditorPanel(frame: $0, hiddenFromCapture: $1)
        })
        window.panel.setFrame(frame, display: false)
        window.panel.title = title
        window.panel.minSize = CGSize(width: min(minSize.width, area.width), height: min(minSize.height, area.height))
        return window
    }

    /// The card that helps with a switch in System Settings.
    public func makeGuide(frame: CGRect) -> StealthWindow {
        register(StealthWindow(frame: frame, factory: self) { GuidePanel(frame: $0, hiddenFromCapture: $1) })
    }

    /// Windows of the self-test: a control anyone can capture, and a sentinel hidden like the rest of the
    /// app, on top of it. They live for a moment and ignore the setting, so they are not registered.
    func makeProbePair(control: CGRect, sentinel: CGRect) -> (control: ProbePanel, sentinel: ProbePanel) {
        let below = ProbePanel(frame: control, color: .control, above: nil, hiddenFromCapture: false)
        let above = ProbePanel(frame: sentinel, color: .sentinel, above: below, hiddenFromCapture: true)
        return (below, above)
    }

    /// One is enough for the whole app, and it is never seen.
    private(set) lazy var keyboardReturn = KeyboardReturnPanel()

    private func register(_ window: StealthWindow) -> StealthWindow {
        live.append(window)
        return window
    }

    fileprivate func forget(_ window: StealthWindow) { live.removeAll { $0 === window } }
}
