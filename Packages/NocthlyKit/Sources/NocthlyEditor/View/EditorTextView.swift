import AppKit
import NocthlyDesign

/// The text itself. Keys and clicks that mean something in Markdown go to the engine first.
final class EditorTextView: NSTextView, ChoosesKeyboard {
    weak var engine: EditorEngine?
    private var wantsFocus = false
    /// A click on a tick or a link, until the button goes up. A drag turns it into a selection.
    private var pendingClick: (action: EditorEngine.ClickAction, event: NSEvent)?

    func setUp() {
        isRichText = false
        importsGraphics = false
        // The engine keeps the steps.
        allowsUndo = false
        drawsBackground = false
        textContainerInset = NSSize(width: 4, height: 8)
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        insertionPointColor = EditorTheme.caret
        selectedTextAttributes = [.backgroundColor: EditorTheme.selection]
        smartInsertDeleteEnabled = false

        // Everything below opens windows of its own, which screen sharing would show, or changes Markdown behind
        // the writer's back.
        writingToolsBehavior = .none
        inlinePredictionType = .no
        mathExpressionCompletionType = .no
        usesFontPanel = false
        usesRuler = false
        usesInspectorBar = false
        usesFindBar = false
        usesFindPanel = false
        displaysLinkToolTips = false
        allowsCharacterPickerTouchBarItem = false
        usesRolloverButtonForSelection = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryClick)
        updateDragTypeRegistration()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    // MARK: - Typing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard isEditable else { return }
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        let isComposed = hasMarkedText()
        if engine?.willType(text, replacing: replacementRange) == true { return }
        engine?.isComposing = isComposed
        super.insertText(string, replacementRange: replacementRange)
        engine?.isComposing = false
        engine?.didType(text, isComposed: isComposed)
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let isOngoing = hasMarkedText()
        if !isOngoing { engine?.willCompose() }
        engine?.isComposing = isOngoing
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        engine?.isComposing = false
    }

    override func insertNewline(_ sender: Any?) {
        guard let engine else { return super.insertNewline(sender) }
        if engine.chooseHighlighted() || engine.edit(ListEditing.newline) { return }
        insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Shift-Return.
    override func insertLineBreak(_ sender: Any?) {
        if engine?.edit(ListEditing.softBreak) != true { super.insertNewline(sender) }
    }

    /// Option-Return.
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertLineBreak(sender) }

    override func insertTab(_ sender: Any?) {
        guard let engine, !engine.chooseHighlighted(), !engine.answerMark(accepts: true), !engine.shift(deeper: true) else { return }
        // A real tab at the start of a line would mean code in Markdown.
        insertText("  ", replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    override func insertBacktab(_ sender: Any?) { _ = engine?.shift(deeper: false) }

    override func deleteBackward(_ sender: Any?) {
        let isHandled = engine?.edit { TypingRules.deleteBackward(in: $0, selection: $1) ?? ListEditing.deleteBackward(in: $0, selection: $1) }
        if isHandled != true { super.deleteBackward(sender) }
    }

    override func moveUp(_ sender: Any?) {
        if engine?.movePopup(by: -1) != true { super.moveUp(sender) }
    }

    override func moveDown(_ sender: Any?) {
        if engine?.movePopup(by: 1) != true { super.moveDown(sender) }
    }

    /// Esc. What is not used here goes on to the panel.
    override func cancelOperation(_ sender: Any?) {
        if engine?.cancel() == true { return }
        if let event = window?.currentEvent, event.type == .keyDown { nextResponder?.keyDown(with: event) }
    }

    /// Esc and F5 would open the system's list of words.
    override func complete(_ sender: Any?) {}

    /// The app has no menu bar to provide the usual shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let engine, let shortcut = Self.shortcut(for: event) else { return super.performKeyEquivalent(with: event) }
        let isFocused = window?.firstResponder === self
        // The search keeps working from its own field.
        let isForSearch = engine.model.isFinding && [.format(.find), .findNext, .findPrevious].contains(shortcut)
        guard isFocused || isForSearch, isEditable || shortcut.isReadOnly else { return super.performKeyEquivalent(with: event) }
        engine.perform(shortcut)
        return true
    }

    private static func shortcut(for event: NSEvent) -> EditorShortcut? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags
        let pairs: [(NSEvent.ModifierFlags, EditorShortcut.Modifiers)] = [
            (.command, .command), (.shift, .shift), (.option, .option), (.control, .control),
        ]
        let modifiers = pairs.reduce(into: EditorShortcut.Modifiers()) { if flags.contains($1.0) { $0.insert($1.1) } }
        // With Command down, layouts that are not Latin type Latin letters.
        return EditorShortcut(characters: event.characters, modifiers: modifiers)
            ?? EditorShortcut(characters: event.charactersIgnoringModifiers, modifiers: modifiers)
    }

    // MARK: - Pasteboard

    override func paste(_ sender: Any?) { engine?.insert(from: .general) }
    override func pasteAsRichText(_ sender: Any?) { engine?.insert(from: .general) }
    override func pasteAsPlainText(_ sender: Any?) { engine?.insert(from: .general, isPlain: true) }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        isEditable ? [.fileURL, .png, NSPasteboard.PasteboardType("public.jpeg"), .tiff, .html, .string] : []
    }

    /// The text system only knows about text. Pictures get a caret that follows them.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingEntered(sender)
        return holdsPicture(sender) ? followPicture(sender) : operation
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        holdsPicture(sender) ? followPicture(sender) : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        holdsPicture(sender) || super.prepareForDragOperation(sender)
    }

    private func holdsPicture(_ sender: any NSDraggingInfo) -> Bool {
        guard isEditable, engine?.storesImages == true else { return false }
        return sender.draggingPasteboard.availableType(from: [.fileURL, .png, NSPasteboard.PasteboardType("public.jpeg"), .tiff]) != nil
    }

    private func followPicture(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let position = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        if selectedRange().location != position { setSelectedRange(NSRange(location: position, length: 0)) }
        return .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard isEditable, let engine else { return false }
        let position = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        setSelectedRange(NSRange(location: position, length: 0))
        takeFocus()
        return engine.insert(from: sender.draggingPasteboard)
    }

    /// The picture that follows the pointer is a window of the system.
    override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool { false }

    // MARK: - Pointer

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        engine?.closePopup()
        // Control-click is a right click.
        if event.modifierFlags.contains(.control) { return }
        if let action = action(for: event) {
            pendingClick = (action, event)
        } else {
            pendingClick = nil
            select(with: event)
        }
    }

    /// The text view follows the pointer by itself, normally until the button is up again.
    private func select(with event: NSEvent) {
        engine?.pointerWentDown()
        super.mouseDown(with: event)
        if NSEvent.pressedMouseButtons & 1 == 0 { engine?.pointerWentUp() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pendingClick else { return super.mouseDragged(with: event) }
        let start = pendingClick.event.locationInWindow
        guard hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        self.pendingClick = nil
        select(with: pendingClick.event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let pendingClick else {
            super.mouseUp(with: event)
            engine?.pointerWentUp()
            return
        }
        self.pendingClick = nil
        engine?.perform(pendingClick.action)
    }

    override func mouseMoved(with event: NSEvent) {
        if action(for: event) != nil { NSCursor.pointingHand.set() } else { super.mouseMoved(with: event) }
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(point) else { return }
        let isLink = engine?.action(at: point, isCommand: event.modifierFlags.contains(.command)) != nil
        (isLink ? NSCursor.pointingHand : .iBeam).set()
    }

    /// A tick or a link does what it does while the person goes on typing somewhere else.
    func takesKeyboard(at point: NSPoint) -> Bool {
        isEditable && engine?.action(at: convert(point, from: nil), isCommand: false) == nil
    }

    private func action(for event: NSEvent) -> EditorEngine.ClickAction? {
        engine?.action(at: convert(event.locationInWindow, from: nil), isCommand: event.modifierFlags.contains(.command))
    }

    // MARK: - System interface that must not appear

    override func menu(for event: NSEvent) -> NSMenu? { nil }
    override func rightMouseDown(with event: NSEvent) {}
    override func quickLook(with event: NSEvent) {}
    override func makeTouchBar() -> NSTouchBar? { nil }
    override func showGuessPanel(_ sender: Any?) {}
    override func checkSpelling(_ sender: Any?) {}
    override func performFindPanelAction(_ sender: Any?) {}
    override func performTextFinderAction(_ sender: Any?) {}
    override func orderFrontSharingServicePicker(_ sender: Any?) {}

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
    ) -> Any? { nil }

    // MARK: - Focus and size

    /// Remembered until there is a window.
    func takeFocus() {
        wantsFocus = true
        guard let window, window.firstResponder !== self else { return }
        window.makeFirstResponder(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocus { takeFocus() }
    }

    override func becomeFirstResponder() -> Bool {
        let isAccepted = super.becomeFirstResponder()
        if isAccepted { reportFocus() }
        return isAccepted
    }

    override func resignFirstResponder() -> Bool {
        let isAccepted = super.resignFirstResponder()
        if isAccepted {
            wantsFocus = false
            reportFocus()
        }
        return isAccepted
    }

    /// The window only changes its first responder after these calls, sometimes in the middle of an update of SwiftUI.
    private func reportFocus() {
        Task { [weak self] in self?.engine?.focusChanged() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let isNewWidth = newSize.width != frame.width
        super.setFrameSize(newSize)
        if isNewWidth { engine?.widthChanged() }
    }
}

/// Scrolls the text without bars of its own, and tells how far it is.
final class EditorScrollView: NSScrollView {
    var onScroll: (() -> Void)?
    /// What is in sight became taller or shorter.
    var onResize: (() -> Void)?
    /// Where the last line ends. The text view measures only what it has drawn, and goes back to that by itself.
    var textHeight: CGFloat = 0 { didSet { if textHeight != oldValue { stretch() } } }
    private let text: NSTextView

    init(textView: NSTextView) {
        text = textView
        super.init(frame: .zero)
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = false
        hasHorizontalScroller = false
        automaticallyAdjustsContentInsets = false
        contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 24, right: 0)
        documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func tile() {
        super.tile()
        if stretch() { onResize?() }
    }

    /// Clicks below a short text still reach it.
    @discardableResult
    private func stretch() -> Bool {
        let height = max(contentSize.height - contentInsets.bottom, textHeight, 0)
        guard text.minSize.height != height else { return false }
        text.minSize = NSSize(width: 0, height: height)
        if text.frame.height < height || textHeight > 0 { text.setFrameSize(NSSize(width: text.frame.width, height: height)) }
        return true
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        onScroll?()
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }
}
