import AppKit
import NocthlyCore
import SwiftUI

/// Keys that do something else than edit where a line to type in drives a list.
public nonisolated enum NFieldKey: Sendable {
    case up, down, tab, optionReturn, escape

    /// - Parameter command: the name of the command AppKit makes of the key.
    init?(command: String) {
        switch command {
        case "moveUp:": self = .up
        case "moveDown:": self = .down
        case "insertTab:": self = .tab
        case "insertNewlineIgnoringFieldEditor:": self = .optionReturn
        case "cancelOperation:": self = .escape
        default: return nil
        }
    }
}

/// A text box that grows with its content. Return submits and Shift-Return breaks the line.
public struct NTextArea: View {
    private let placeholder: String
    @Binding private var text: String
    private let lines: ClosedRange<Int>
    private let style: NTextStyle
    private let isBordered: Bool
    private let autofocus: Bool
    private let externalFocus: Binding<Bool>?
    private let voice: FieldDictation?
    private let mentionField: NMentionField?
    private let mentions: [NMention]
    private let onPasteImage: (@MainActor (Data) -> Void)?
    private let onFiles: (@MainActor ([URL]) -> Void)?
    private let onKey: (@MainActor (NFieldKey) -> Bool)?
    private let onSubmit: (@MainActor () -> Void)?
    @State private var contentHeight: CGFloat = 0
    @State private var isFocused = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.nForcedState) private var forced
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nWritingTurn) private var turn

    /// - Parameters:
    ///   - lines: smallest and largest height, in lines; past the largest it scrolls.
    ///   - style: the size of the text.
    ///   - isBordered: a quiet surface behind it, for long text such as instructions.
    ///   - voice: writes here what the person says. Give the same one to an `NDictationButton`.
    ///   - mentionField: tells what is being looked for after an "@", and takes what was chosen.
    ///   - mentions: what the text points to. Each one is drawn and edited as one piece.
    ///   - onPasteImage: PNG data of an image pasted into the box. Without it, images are ignored.
    ///   - onFiles: files pasted into the box or dropped on it. Without it, their names are written.
    ///   - onKey: asked before the text uses one of these keys. True when it was used. Never while a word is composed.
    ///   - onSubmit: Return. Without it, Return breaks the line.
    public init(
        _ placeholder: String, text: Binding<String>, lines: ClosedRange<Int> = 1...8, style: NTextStyle = .body, isBordered: Bool = true,
        autofocus: Bool = false, isFocused: Binding<Bool>? = nil, voice: FieldDictation? = nil,
        mentionField: NMentionField? = nil, mentions: [NMention] = [],
        onPasteImage: (@MainActor (Data) -> Void)? = nil, onFiles: (@MainActor ([URL]) -> Void)? = nil,
        onKey: (@MainActor (NFieldKey) -> Bool)? = nil, onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.lines = lines
        self.style = style
        self.isBordered = isBordered
        self.autofocus = autofocus
        externalFocus = isFocused
        self.voice = voice
        self.mentionField = mentionField
        self.mentions = mentions
        self.onPasteImage = onPasteImage
        self.onFiles = onFiles
        self.onKey = onKey
        self.onSubmit = onSubmit
    }

    public var body: some View {
        ComposerText(
            text: $text, height: $contentHeight, isFocused: $isFocused, placeholder: placeholder, style: style,
            isEnabled: isEnabled, voice: voice, unsettled: voice?.unsettled, mentionField: mentionField,
            mentions: mentions, onPasteImage: onPasteImage, onFiles: onFiles, onKey: onKey,
            onSubmit: onSubmit
        )
        .frame(height: height)
        .overlay(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .nText(style, NTheme.placeholder)
                    .lineLimit(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    // Gone with the first letter, whatever else is moving.
                    .transition(.identity)
            }
        }
        .padding(.horizontal, isBordered ? NTheme.Space.m : 0)
        .padding(.vertical, isBordered ? 9 : 0)
        .background { if isBordered { shape.fill(NTheme.surface) } }
        .overlay {
            if isBordered { shape.strokeBorder(NTheme.textPrimary.opacity(hasFocus ? 0.35 : 0), lineWidth: NTheme.hairline * 2) }
        }
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .keyboardZone()
        .opacity(isEnabled ? 1 : 0.38)
        .animation(NMotion.hover, value: hasFocus)
        .onChange(of: text) { _, new in voice?.fieldChanged(to: new) }
        .onChange(of: isFocused) { _, new in
            if let externalFocus, externalFocus.wrappedValue != new { externalFocus.wrappedValue = new }
        }
        .onChange(of: externalFocus?.wrappedValue) { _, new in
            if let new, new != isFocused { isFocused = new }
        }
        .onChange(of: turn) { if autofocus { isFocused = true } }
        .onAppear {
            if autofocus || externalFocus?.wrappedValue == true { isFocused = true }
        }
    }

    private var hasFocus: Bool { forced?.isFocused ?? (isFocused && hasKeyboard) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var height: CGFloat {
        TextAreaMath.height(content: contentHeight, line: ComposerText.lineHeight(style), lines: lines)
    }
}

nonisolated enum TextAreaMath {
    static func height(content: CGFloat, line: CGFloat, lines: ClosedRange<Int>) -> CGFloat {
        let smallest = line * CGFloat(max(lines.lowerBound, 1))
        let largest = line * CGFloat(max(lines.upperBound, 1))
        return min(max(content, smallest), largest).rounded(.up)
    }
}

private struct ComposerText: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var isFocused: Bool
    let placeholder: String
    let style: NTextStyle
    let isEnabled: Bool
    let voice: FieldDictation?
    /// Words that may still change, drawn softer.
    let unsettled: NSRange?
    let mentionField: NMentionField?
    let mentions: [NMention]
    let onPasteImage: (@MainActor (Data) -> Void)?
    let onFiles: (@MainActor ([URL]) -> Void)?
    let onKey: (@MainActor (NFieldKey) -> Bool)?
    let onSubmit: (@MainActor () -> Void)?

    static func lineHeight(_ style: NTextStyle) -> CGFloat { NSLayoutManager().defaultLineHeight(for: style.platformFont) }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = context.coordinator.textView
        view.delegate = context.coordinator
        view.font = style.platformFont
        view.typingAttributes[.kern] = style.tracking
        view.textColor = .white
        view.insertionPointColor = .white
        view.selectedTextAttributes = [.backgroundColor: NSColor(white: 1, alpha: 0.24)]
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // These open windows of their own, which screen sharing would show.
        view.isAutomaticTextCompletionEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.writingToolsBehavior = .none
        view.usesFontPanel = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.setAccessibilityLabel(placeholder)

        let scroll = ComposerScroll()
        scroll.onResize = { [weak coordinator = context.coordinator] in coordinator?.showStart() }
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.documentView = view
        context.coordinator.join()
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) { coordinator.leave() }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let view = coordinator.textView
        view.isEditable = isEnabled
        view.isSelectable = isEnabled
        view.onSubmit = onSubmit
        view.onPasteImage = onPasteImage
        view.onFiles = onFiles
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            // The steps to undo speak of text that is gone, and AppKit raises an exception when it applies one.
            coordinator.history.removeAllActions()
            view.setSelectedRange(NSRange(location: voice?.caret(in: text) ?? (text as NSString).length, length: 0))
            coordinator.measure()
            coordinator.showStart()
            coordinator.isPainted = false
        }
        coordinator.paint(unsettled, mentions)
        if coordinator.lastFocus != isFocused {
            coordinator.lastFocus = isFocused
            view.wantsFocus = isFocused
            view.applyFocus()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerText
        /// Only a change of the binding moves the focus; a click may have moved it since.
        var lastFocus = false
        /// The storage owns the text system; the text view alone does not keep it alive.
        private let storage = NSTextStorage()
        private let layout = MentionLayout()
        private let container: NSTextContainer
        let textView: ComposerTextView
        /// What is drawn softer now, and the mentions that are drawn.
        private var softened: NSRange?
        private var painted: [NMention] = []
        var isPainted = false
        private var isSpaced = false
        /// The text the places of the mentions belong to.
        private var paintedText = ""
        private var wantedQuery: String?
        /// The "@" whose list the person closed.
        private var dismissed: Int?
        private let id = UUID()
        /// Its own, because the one of the window is shared by every field.
        let history = UndoManager()

        init(_ parent: ComposerText) {
            self.parent = parent
            container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
            container.widthTracksTextView = true
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            textView = ComposerTextView(frame: .zero, textContainer: container)
            super.init()
            textView.onWidthChange = { [weak self] in self?.measure() }
            textView.onFocusChange = { [weak self] focused in
                // First responder changes arrive while SwiftUI is updating.
                Task { @MainActor in self?.parent.isFocused = focused }
            }
        }

        func undoManager(for view: NSTextView) -> UndoManager? { history }

        func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
            let key = NFieldKey(command: NSStringFromSelector(command))
            if key == .escape, let voice = parent.voice, voice.isOn {
                voice.giveUp()
                return true
            }
            guard let onKey = parent.onKey, let key else { return false }
            if onKey(key) { return true }
            guard key == .escape else { return false }
            // The text view would keep it and do nothing. Passed on, it reaches whoever has a use for it.
            textView.nextResponder?.doCommand(by: command)
            return true
        }

        func textDidChange(_ notification: Notification) {
            parent.text = textView.string
            isPainted = false
            paint(softened, parent.mentions)
            measure()
            lookForMention()
        }

        // MARK: Mentions

        /// None between a change of the text and the next drawing: the caret moves in between, and the places would be those of before.
        private var mentions: [NSRange] { storage.string == paintedText ? layout.ranges : [] }

        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
            guard text?.isEmpty == true, let whole = MentionMath.deletion(range, around: mentions) else { return true }
            view.insertText("", replacementRange: whole)
            return false
        }

        func textView(
            _ view: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange
        ) -> NSRange {
            let mentions = mentions
            guard !mentions.isEmpty, !view.hasMarkedText() else { return new }
            return new.length == 0
                ? NSRange(location: MentionMath.caret(new.location, from: old.location, around: mentions), length: 0)
                : MentionMath.selection(new, around: mentions)
        }

        private var mentionRange: NSRange? {
            let caret = textView.selectedRange(), text = textView.string
            guard caret.length == 0, !mentions.contains(where: { $0.location < caret.location && caret.location <= $0.upperBound }),
                  let place = Range(caret, in: text), let found = MentionText.query(in: text, before: place.lowerBound) else { return nil }
            return NSRange(found, in: text)
        }

        func lookForMention() {
            guard let field = parent.mentionField else { return }
            let range = mentionRange
            if range?.location != dismissed { dismissed = nil }
            let query = range.flatMap { $0.location == dismissed ? nil : (textView.string as NSString).substring(with: $0) }
            guard query != wantedQuery || query != field.query else { return }
            wantedQuery = query
            // The caret also moves while SwiftUI is updating.
            Task { if field.query != self.wantedQuery { field.query = self.wantedQuery } }
        }

        private func connectMentions() {
            guard let field = parent.mentionField else { return }
            field.insertion = { [weak self] mention in
                guard let self else { return }
                let caret = textView.selectedRange()
                let range = mentionRange.map { NSRange(location: $0.location - 1, length: $0.length + 1) } ?? caret
                let text = textView.string as NSString
                let hasSpace = range.upperBound < text.length && text.substring(with: NSRange(location: range.upperBound, length: 1)) == " "
                // The field hears of the new mention only in the next update, and would look for its name until then.
                dismissed = range.location + 1
                textView.insertText(mention + (hasSpace ? "" : " "), replacementRange: range)
            }
            field.beginning = { [weak self] in
                guard let self else { return }
                textView.wantsFocus = true
                textView.applyFocus()
                let caret = textView.selectedRange(), text = textView.string as NSString
                let isLoose = caret.location == 0 || text.substring(with: NSRange(location: caret.location - 1, length: 1)).allSatisfy(\.isWhitespace)
                textView.insertText(isLoose ? "@" : " @", replacementRange: caret)
            }
            field.dismissal = { [weak self] in self?.dismissed = self?.mentionRange?.location }
        }

        private func disconnectMentions() {
            guard let field = parent.mentionField else { return }
            (field.insertion, field.beginning, field.dismissal) = (nil, nil, nil)
            Task { field.query = nil }
        }

        /// Some input methods only tell of a change once the word is done. The caret moves with the first key, and the
        /// placeholder has to leave then.
        func textViewDidChangeSelection(_ notification: Notification) {
            if textView.hasMarkedText(), parent.text.isEmpty != textView.string.isEmpty { parent.text = textView.string }
            lookForMention()
        }

        /// The caret is at the end, and a text that does not fit would show its end to somebody who only wants to read it.
        func showStart() {
            guard textView.window?.firstResponder !== textView else { return }
            // What is being said is at the caret.
            if parent.voice?.isOn == true { return textView.scrollRangeToVisible(textView.selectedRange()) }
            textView.scroll(.zero)
        }

        // MARK: Voice

        /// It may put back what was said before, which SwiftUI does not take while it is updating.
        func join() {
            connectMentions()
            guard let voice = parent.voice else { return }
            let field = FieldDictation.Field(
                id: id, read: { self.parent.text }, write: { self.parent.text = $0 }, caret: { self.textView.selectedRange().upperBound }
            )
            Task { voice.enter(field) }
        }

        func leave() {
            disconnectMentions()
            guard let voice = parent.voice else { return }
            Task { [id] in voice.leave(id) }
        }

        func paint(_ range: NSRange?, _ mentions: [NMention]) {
            guard !isPainted || range != softened || mentions != painted else { return }
            (isPainted, softened, painted) = (true, range, mentions)
            let whole = NSRange(location: 0, length: storage.length)
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
            let text = storage.string
            paintedText = text
            layout.pills = MentionText.ranges(of: mentions.map(\.text), in: text).map { index, range in
                MentionLayout.Pill(range: NSRange(range, in: text), image: MentionArt.image(of: mentions[index]))
            }
            // Real attributes, because they make room. Not while a word is being composed, which has attributes of its own.
            if !textView.hasMarkedText(), !layout.pills.isEmpty || isSpaced {
                storage.beginEditing()
                storage.removeAttribute(.kern, range: whole)
                for range in layout.ranges { storage.addAttribute(.kern, value: MentionLayout.gap, range: NSRange(location: range.location, length: 1)) }
                storage.endEditing()
                isSpaced = !layout.pills.isEmpty
                measure()
            }
            // The mark goes where the "@" is.
            for range in layout.ranges {
                layout.addTemporaryAttribute(.foregroundColor, value: NSColor.clear, forCharacterRange: NSRange(location: range.location, length: 1))
            }
            layout.invalidateDisplay(forCharacterRange: whole)
            guard let range, range.upperBound <= storage.length else { return }
            layout.addTemporaryAttribute(.foregroundColor, value: NSColor(white: 1, alpha: 0.45), forCharacterRange: range)
        }

        func measure() {
            layout.ensureLayout(for: container)
            let height = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
            guard abs(height - parent.height) > 0.5 else { return }
            Task { @MainActor [weak self] in self?.parent.height = height }
        }
    }
}

/// Draws the surface of the mentions behind their letters.
private nonisolated final class MentionLayout: NSLayoutManager {
    struct Pill {
        var range: NSRange
        var image: NSImage?
    }

    /// Between the mark and the name.
    static let gap: CGFloat = 5

    var pills: [Pill] = []
    var ranges: [NSRange] { pills.map(\.range) }

    override func drawBackground(forGlyphRange visible: NSRange, at origin: NSPoint) {
        for pill in pills {
            let glyphs = glyphRange(forCharacterRange: pill.range, actualCharacterRange: nil)
            guard NSIntersectionRange(glyphs, visible).length > 0, let container = textContainer(forGlyphAt: glyphs.location, effectiveRange: nil) else { continue }
            NSColor(white: 1, alpha: 0.13).setFill()
            // One for each line, when it goes on in the next.
            enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                NSBezierPath(roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -2, dy: 0.5), xRadius: 6, yRadius: 6).fill()
            }
            guard let image = pill.image else { continue }
            let at = boundingRect(forGlyphRange: NSRange(location: glyphs.location, length: 1), in: container).offsetBy(dx: origin.x, dy: origin.y)
            let side: CGFloat = 13
            image.draw(
                in: NSRect(x: at.minX + 1, y: at.midY - side / 2, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1,
                respectFlipped: true, hints: nil
            )
        }
        super.drawBackground(forGlyphRange: visible, at: origin)
    }
}

/// The marks of the mentions as pictures, which is what the text system can draw.
private enum MentionArt {
    private static var known: [String: NSImage] = [:]

    static func image(of mention: NMention) -> NSImage? {
        let key = mention.iconID ?? mention.name
        if let image = known[key] { return image }
        let renderer = ImageRenderer(content: ServiceIcon(id: mention.iconID, name: mention.name, size: 13))
        renderer.scale = 3
        let image = renderer.cgImage.map { NSImage(cgImage: $0, size: NSSize(width: 13, height: 13)) }
        known[key] = image
        return image
    }
}

private final class ComposerScroll: NSScrollView {
    var onResize: (@MainActor () -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        let isNew = newSize != frame.size
        super.setFrameSize(newSize)
        if isNew { onResize?() }
    }
}

private final class ComposerTextView: NSTextView {
    var onSubmit: (@MainActor () -> Void)?
    var onPasteImage: (@MainActor (Data) -> Void)?
    var onFiles: (@MainActor ([URL]) -> Void)?
    var onFocusChange: (@MainActor (Bool) -> Void)?
    var onWidthChange: (@MainActor () -> Void)?
    var wantsFocus = false

    /// Not called while an input method is composing, so Return can still confirm the composition.
    override func insertNewline(_ sender: Any?) {
        let modifiers = NSApplication.shared.currentEvent?.modifierFlags ?? []
        if let onSubmit, !modifiers.contains(.shift), !modifiers.contains(.option) {
            onSubmit()
        } else {
            super.insertNewline(sender)
        }
    }

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        // A file comes with its name as text, and with its icon as a picture.
        if let onFiles, let files = Self.files(in: pasteboard) {
            onFiles(files)
        } else if let onPasteImage, pasteboard.string(forType: .string) == nil, let image = Self.pngData(from: pasteboard) {
            onPasteImage(image)
        } else {
            pasteAsPlainText(sender)
        }
    }

    private static func files(in pasteboard: NSPasteboard) -> [URL]? {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return files?.isEmpty == false ? files : nil
    }

    // Text that is dragged goes into the text, as ever. A file would leave its path there.

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        takes(sender) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        takes(sender) ? .copy : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        takes(sender) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard takes(sender), let files = Self.files(in: sender.draggingPasteboard) else { return super.performDragOperation(sender) }
        onFiles?(files)
        return true
    }

    private func takes(_ sender: any NSDraggingInfo) -> Bool {
        onFiles != nil && sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// A menu-less accessory app gets no editing shortcuts from the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (modifiers, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "v"): paste(nil)
        case (.command, "c"): copy(nil)
        case (.command, "x"): cut(nil)
        case (.command, "a"): selectAll(nil)
        case (.command, "z"): undoManager?.undo()
        case ([.command, .shift], "z"): undoManager?.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            wantsFocus = true
            onFocusChange?(true)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            wantsFocus = false
            onFocusChange?(false)
        }
        return accepted
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { onWidthChange?() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocus { applyFocus() }
    }

    func applyFocus() {
        guard let window else { return }
        if wantsFocus, window.firstResponder !== self {
            window.makeFirstResponder(self)
        } else if !wantsFocus, window.firstResponder === self {
            window.makeFirstResponder(nil)
        }
    }

    private static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        guard let tiff = pasteboard.data(forType: .tiff), let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
