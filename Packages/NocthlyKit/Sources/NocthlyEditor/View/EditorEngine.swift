import AppKit
import NocthlyCore
import NocthlyDesign
import UniformTypeIdentifiers

/// Joins the text system, the Markdown rules and the views around the text.
///
/// The text storage only ever holds plain text. Lines are styled when TextKit asks for them, so opening a long note
/// costs what is visible and typing costs one line.
final class EditorEngine: NSObject {
    let model: EditorModel
    let scrollView: EditorScrollView
    let textView: EditorTextView
    // The text view alone does not keep the text system alive.
    private let storage = NSTextStorage()
    private let content = NSTextContentStorage()
    private let layout = NSTextLayoutManager()
    private let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))

    /// The same text as the storage, read as Markdown.
    private(set) var document = MarkdownDocument("")
    private var theme = EditorTheme(fontSize: 15)
    private let pictures = EditorPictures()
    private var hooks = EditorHooks()
    private var send: (String) -> Void = { _ in }
    private weak var controller: EditorController?
    /// What the binding has. Comparing with the very same string costs nothing.
    private var sharedText = ""

    /// Lines whose look changed since the last refresh.
    private var staleLines: Range<Int>?
    /// The ones among them that TextKit builds again by itself, because their text changed.
    private var rebuiltLines: ClosedRange<Int>?
    /// TextKit asked for a line before the edit was read, and got it without styles.
    private var hasMissedLine = false
    /// The line whose Markdown shows, because the caret is in it.
    private var openLine: Int?
    private var titlesFirstLine = false
    private var isCaretTall = false
    private var finder = TextFinder()
    /// Of the tables measured since the last edit, however wide they are.
    private var tables: [(block: ClosedRange<Int>, columns: TableLayout.Columns?)] = []
    /// What the lines were styled for.
    private var styledWidth: CGFloat = 0
    /// The text view's own undo does not bring back what the engine changes.
    private var history = EditHistory()
    private var undoGrouping = UndoGrouping()
    private var isRecording = true
    /// An input method is replacing the text it wrote.
    var isComposing = false
    /// Text changed since the last search, so what is highlighted on screen may be anywhere.
    private var isSearchStale = false

    /// The panel has the keyboard. Without it the caret of the text is only where it was.
    private var hasKeyboard = true
    private var reducesMotion = false
    /// The button is down over the text, which must not move under it.
    private var isTracking = false
    /// Nobody writes in a snapshot, but it shows what writing looks like.
    private var isStaged = false
    /// Text the screen asked to mark. `nil` in `range` is all of it.
    private var marking: (mark: EditorMark, range: Range<Int>?)?
    /// What the last edit wrote.
    private var lastWritten: Range<Int>?
    /// The task whose tick is still being drawn, and how many lines there were then.
    private var settling: (line: Int, count: Int)?

    private var slashStart: Int?
    /// Where Esc closed a list, so that it stays closed.
    private var dismissedLink: Int?
    private var restingPointer = CGPoint.zero
    private var isTyping = false
    private var suggestionTask: Task<Void, Never>?
    private var findTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var stripTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var heightTask: Task<Void, Never>?
    private var layoutTask: Task<Void, Never>?
    /// An edit scrolls to the caret at once, but no further than the text view goes, which grows only afterwards.
    private var revealsCaret = false

    init(model: EditorModel) {
        self.model = model
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.textContainer = container
        content.textStorage = storage
        content.addTextLayoutManager(layout)
        textView = EditorTextView(frame: .zero, textContainer: container)
        scrollView = EditorScrollView(textView: textView)
        super.init()
        model.engine = self
        content.delegate = self
        layout.delegate = self
        storage.delegate = self
        textView.engine = self
        textView.delegate = self
        textView.setUp()
        applyTheme()
        scrollView.onScroll = { [weak self] in self?.scrolled() }
        scrollView.onResize = { [weak self] in
            // In the middle of a layout of the views.
            Task { self?.growToText() }
        }
        pictures.onChange = { [weak self] in self?.refreshPicture($0) }
    }

    /// Everything that comes from the screen, on each of its updates.
    func update(
        text: String, controller: EditorController, fontSize: CGFloat, isEditable: Bool, label: String, hooks: EditorHooks,
        titlesFirstLine: Bool = false, hasKeyboard: Bool = true, reducesMotion: Bool = false, send: @escaping (String) -> Void
    ) {
        self.hooks = hooks
        self.send = send
        self.reducesMotion = reducesMotion
        if self.controller !== controller || controller.target !== self {
            self.controller = controller
            controller.target = self
            publish()
        }
        if theme.fontSize != fontSize || self.titlesFirstLine != titlesFirstLine {
            self.titlesFirstLine = titlesFirstLine
            if theme.fontSize != fontSize { theme = EditorTheme(fontSize: fontSize) }
            applyTheme()
            refresh(0..<document.lines.count)
        }
        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
            if !isEditable { closePopup() }
            updateOpenLine()
        }
        if self.hasKeyboard != hasKeyboard {
            self.hasKeyboard = hasKeyboard
            // The views around this one are in the middle of their own update.
            Task { [weak self] in self?.focusChanged() }
        }
        textView.setAccessibilityLabel(label)
        if text != sharedText, !textView.hasMarkedText() { load(text) }
    }

    func stop() {
        for task in [suggestionTask, findTask, publishTask, openTask, stripTask, tickTask, heightTask, layoutTask] { task?.cancel() }
        pictures.stop()
        closePopup()
        if controller?.target === self {
            controller?.target = nil
            controller?.isFocused = false
        }
    }

    // MARK: - Text

    var selection: Range<Int> { Range(textView.selectedRange()).clamped(to: 0..<document.count) }
    private var hasFocus: Bool { isStaged || hasKeyboard && textView.window?.firstResponder === textView }
    private var caretLine: Int? { hasFocus ? document.lineIndex(at: selection.lowerBound) : nil }

    /// Text that changed outside the editor. The caret stays with the words around it.
    private func load(_ text: String) {
        sharedText = text
        let edit = TextEdit.difference(from: document.units, to: Array(text.utf16), selection: selection)
        guard edit.changesText else { return }
        let isFirst = document.count == 0
        let changes = [EditSession.Change(edit.range, edit.replacement)]
        let lower = EditSession.map(selection.lowerBound, through: changes, staysBefore: true)
        let upper = EditSession.map(selection.upperBound, through: changes, staysBefore: true)
        closePopup()
        isRecording = false
        replace(edit)
        isRecording = true
        refreshStaleLines()
        if isCaretTall != isTitleAwaited { updateCaretSize() }
        // Steps recorded for the old text would undo the wrong characters.
        history = EditHistory()
        undoGrouping.reset()
        let caret = NSRange(location: lower, length: max(upper - lower, 0))
        textView.setSelectedRange(isFirst ? NSRange(location: document.startingCaret, length: 0) : caret)
        Task { [weak self] in self?.growToText() }
        searchLater()
        publish()
    }

    /// Makes an edit as one step of undo, with the selection before and after it.
    /// - Parameter reveals: scrolls to the caret, now and on undo. A click changes text away from it.
    func apply(_ edit: TextEdit, reveals: Bool = true) {
        guard textView.isEditable else { return }
        guard edit.changesText else { return select(edit.selection, reveals: reveals) }
        history.close()
        guard write(edit, reveals: reveals) else { return }
        history.close(after: edit.selection, reveals: reveals)
        undoGrouping.reset()
        updatePopup()
    }

    private func write(_ edit: TextEdit, reveals: Bool) -> Bool {
        guard textView.shouldChangeText(in: edit.range.nsRange, replacementString: edit.replacement.string) else { return false }
        replace(edit)
        textView.didChangeText()
        select(edit.selection, reveals: reveals)
        revealsCaret = reveals
        return true
    }

    private func replace(_ edit: TextEdit) {
        let new = NSAttributedString(string: edit.replacement.string, attributes: theme.base)
        content.performEditingTransaction { storage.replaceCharacters(in: edit.range.nsRange, with: new) }
    }

    private func select(_ range: Range<Int>, reveals: Bool = true) {
        textView.setSelectedRange(range.nsRange)
        if reveals { textView.scrollRangeToVisible(range.nsRange) }
    }

    private func applyTheme() {
        tables = []
        textView.font = theme.body
        updateCaretSize()
        guard storage.length > 0 else { return }
        content.performEditingTransaction { storage.setAttributes(theme.base, range: NSRange(location: 0, length: storage.length)) }
    }

    /// The caret of an empty note is as tall as the title it waits for.
    private func updateCaretSize() {
        isCaretTall = isTitleAwaited
        var attributes = theme.base
        if isCaretTall { attributes[.font] = theme.titleFont() }
        textView.typingAttributes = attributes
    }

    private var isTitleAwaited: Bool { titlesFirstLine && document.count == 0 }

    // MARK: - Styles

    /// Has TextKit ask again for some lines. The stored text does not change.
    private func refresh(_ lines: Range<Int>) {
        let lines = lines.clamped(to: 0..<document.lines.count)
        guard !lines.isEmpty else { return }
        let range = document.lines[lines.lowerBound].start..<document.lines[lines.upperBound - 1].end
        guard !range.isEmpty, range.upperBound <= storage.length else { return }
        // In the middle of an edit the lines wait for its end.
        guard storage.editedMask.isEmpty else {
            staleLines = staleLines.map { min($0.lowerBound, lines.lowerBound)..<max($0.upperBound, lines.upperBound) } ?? lines
            return
        }
        content.performEditingTransaction { storage.edited(.editedAttributes, range: range.nsRange, changeInLength: 0) }
    }

    private func refreshStaleLines() {
        guard var lines = staleLines?.clamped(to: 0..<document.lines.count) else { return }
        let rebuilt = hasMissedLine ? nil : rebuiltLines
        staleLines = nil
        rebuiltLines = nil
        hasMissedLine = false
        // The columns of a table depend on all its rows.
        for index in [lines.lowerBound, lines.upperBound - 1] where document.lines.indices.contains(index) {
            if let table = document.table(around: index) { lines = min(lines.lowerBound, table.lowerBound)..<max(lines.upperBound, table.upperBound + 1) }
        }
        // Leaving the edited line alone also keeps a composition undisturbed.
        guard let rebuilt else { return refresh(lines) }
        refresh(lines.clamped(to: 0..<rebuilt.lowerBound))
        refresh(lines.clamped(to: rebuilt.upperBound + 1..<max(rebuilt.upperBound + 1, document.lines.count)))
    }

    /// Markdown only shows in the line of the caret. Two lines are laid out again when the caret goes from one to another.
    private func updateOpenLine() {
        // A composition would lose its marks, and text that moves under a pressed button would be selected.
        guard !textView.hasMarkedText(), !isTracking else { return }
        openTask?.cancel()
        let line = lineToOpen
        guard line != openLine else { return }
        let old = openLine
        openLine = line
        for line in [old, line].compactMap(\.self) { refresh(line..<line + 1) }
    }

    private var lineToOpen: Int? {
        guard textView.isEditable, let caretLine else { return nil }
        guard !selection.isEmpty else { return caretLine }
        // To select is not to edit, but what already shows stays where it is.
        return openLine.flatMap { document.lineIndices(in: selection).contains($0) ? $0 : nil }
    }

    private func refreshPicture(_ path: String) {
        for (index, shown) in document.pictures where shown == path { refresh(index..<index + 1) }
        // It took no space until now.
        growSoon()
    }

    /// The columns of the table around a line, or `nil` when it is too wide for them.
    private func columns(around index: Int) -> TableLayout.Columns? {
        table(around: index)?.columns.flatMap { $0.fits(in: container.size.width) ? $0 : nil }
    }

    private func table(around index: Int) -> (block: ClosedRange<Int>, columns: TableLayout.Columns?)? {
        if let known = tables.first(where: { $0.block.contains(index) }) { return known }
        guard let block = document.table(around: index) else { return nil }
        let table = (block: block, columns: measure(block))
        tables.append(table)
        return table
    }

    private func measure(_ block: ClosedRange<Int>) -> TableLayout.Columns? {
        let units = document.units
        var row: (index: Int, runs: [StyleRun])?
        return TableLayout.columns(of: block, in: document, gap: EditorTheme.columnGap) { cell in
            let index = document.lineIndex(at: cell.lowerBound)
            if row?.index != index { row = (index, LineStyle.make(for: index, in: document).runs) }
            return theme.width(ofCell: cell, of: units, runs: row?.runs ?? [], in: document.lines[index], isOpen: false)
        }
    }

    /// Pictures are as wide as the text at most, and a table only has columns while they fit. Nothing else is styled for
    /// a width, and there is a new one in every frame while the list beside the text folds.
    func widthChanged() {
        let old = styledWidth, new = container.size.width
        styledWidth = new
        if old != new {
            // An edit forgets the columns, but not that every table was styled for the old width.
            var index = 0
            while index < document.lines.count {
                guard let table = table(around: index) else {
                    index += 1
                    continue
                }
                index = table.block.upperBound + 1
                if table.columns?.fits(in: old) != table.columns?.fits(in: new) { refresh(table.block.lowerBound..<index) }
            }
            for (index, _) in document.pictures { refresh(index..<index + 1) }
        }
        movePopup()
        // In the middle of a layout of the views that would move.
        Task { [weak self] in
            guard let self else { return }
            // The first width opens the note. While the list beside it folds there is another one in every frame, and
            // each would lay out all the text.
            if scrollView.textHeight == 0 { growToText() } else { growSoon() }
            placeStrips()
        }
    }

    /// The text view starts as tall as what is in sight, and its first layout does not always make it taller. A long
    /// note would then open with its end cut off, and would not scroll until something in it changed.
    private func growToText() {
        guard container.size.width > 0 else { return }
        let reveals = revealsCaret
        revealsCaret = false
        layoutTask?.cancel()
        // Without this, what was not drawn yet counts as a guess.
        if document.count < Self.longText { layout.ensureLayout(for: layout.documentRange) } else { layOutInPieces() }
        measureText(reveals: reveals)
    }

    /// Laid out at once, a text longer than this would be felt.
    private static let longText = 40_000

    /// A guess of the end would leave empty space after it, or cut it off. The pieces leave time for keys and scrolling
    /// between them, and what is already laid out costs nothing.
    private func layOutInPieces() {
        layoutTask = Task { [weak self] in
            var position = 0
            while !Task.isCancelled, let next = self?.layOutPiece(from: position) {
                position = next
                try? await Task.sleep(for: .milliseconds(4))
            }
            if !Task.isCancelled { self?.measureText() }
        }
    }

    /// - Returns: where the next one starts, or `nil` after the last one.
    private func layOutPiece(from position: Int) -> Int? {
        guard position < document.count else { return nil }
        let end = document.line(at: min(position + 4_000, document.count)).end
        guard let range = textRange(position..<end) else { return end }
        // What was guessed above the lines in sight pushes them when it gets its real height. They stay where they are.
        let shown = layout.textViewportLayoutController.viewportRange?.location
        let top = shown.flatMap { layout.textLayoutFragment(for: $0) }?.layoutFragmentFrame.minY
        layout.ensureLayout(for: range)
        let clip = scrollView.contentView
        if let top, let new = shown.flatMap({ layout.textLayoutFragment(for: $0) })?.layoutFragmentFrame.minY, new != top, clip.bounds.minY > 0 {
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + new - top))
            scrollView.reflectScrolledClipView(clip)
        }
        return end
    }

    private func measureText(reveals: Bool = false) {
        var end: CGFloat = 0
        let options: NSTextLayoutFragment.EnumerationOptions = [.reverse, .ensuresLayout, .ensuresExtraLineFragment]
        _ = layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: options) { fragment in
            end = fragment.layoutFragmentFrame.maxY
            return false
        }
        let height = (end + textView.textContainerInset.height * 2).rounded(.up)
        guard scrollView.textHeight != height else { return }
        scrollView.textHeight = height
        if reveals { textView.scrollRangeToVisible(textView.selectedRange()) }
        scrolled()
    }

    /// Once for several changes that come together, such as the letters of a word.
    private func growSoon() {
        heightTask?.cancel()
        layoutTask?.cancel()
        heightTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { self?.growToText() }
        }
    }

    // MARK: - Changes

    private func textChanged() {
        refreshStaleLines()
        updateOpenLine()
        if isCaretTall != isTitleAwaited { updateCaretSize() }
        sharedText = document.text
        send(sharedText)
        searchLater()
        updateStrip()
        if marking != nil { placeMarking() }
        publish()
        revealsCaret = true
        growSoon()
    }

    /// The caret came to the text or left it.
    func focusChanged() {
        updateOpenLine()
        updateStrip()
        if !hasFocus { closePopup() }
        if controller?.isFocused != hasFocus { controller?.isFocused = hasFocus }
    }

    /// The person presses the button over the text.
    func pointerWentDown() {
        isTracking = true
        openTask?.cancel()
        updateStrip()
    }

    func pointerWentUp() {
        guard isTracking else { return }
        isTracking = false
        updateStrip()
        openTask = Task { [weak self] in
            // The second click of a pair looks for the word where it was.
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { self?.updateOpenLine() }
        }
    }

    /// Tells the screen about the caret, once per turn however many changes there were. Never in the middle of an
    /// update of SwiftUI.
    private func publish() {
        guard publishTask == nil else { return }
        publishTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            publishTask = nil
            guard let controller else { return }
            let selection = selection
            let formats = EditorFormats(document, selection: selection)
            let text = selection.isEmpty ? "" : document.units.string(selection)
            if controller.formats != formats { controller.formats = formats }
            if controller.selectedText != text { controller.selectedText = text }
            if controller.canUndo != history.canUndo { controller.canUndo = history.canUndo }
            if controller.canRedo != history.canRedo { controller.canRedo = history.canRedo }
        }
    }

    private func scrolled() {
        let visible = scrollView.contentView.bounds
        let extent = ScrollExtent(
            offset: visible.minY, content: textView.frame.height + scrollView.contentInsets.bottom, container: visible.height
        )
        if model.extent != extent { model.extent = extent }
        movePopup()
        placeStrips()
        if let tick = model.tick, tick.moment == nil, tick.offset != visible.minY { finishTick() }
    }
}

// MARK: - TextKit

extension EditorEngine: @MainActor NSTextStorageDelegate, @MainActor NSTextContentStorageDelegate, @MainActor NSTextLayoutManagerDelegate {
    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        var new = [UInt16](repeating: 0, count: editedRange.length)
        textStorage.mutableString.getCharacters(&new, range: editedRange)
        let old = editedRange.location..<editedRange.location + editedRange.length - delta
        if isRecording { history.record(old, old: Array(document.units[old]), new: new, selection: selection, isComposing: isComposing) }
        let countBefore = document.lines.count
        let lines = document.replace(old, with: new)
        tables = []
        lastWritten = editedRange.location..<editedRange.location + editedRange.length
        if let range = marking?.range {
            let changes = [EditSession.Change(old, new)]
            let lower = EditSession.map(range.lowerBound, through: changes, staysBefore: false)
            marking?.range = lower..<max(EditSession.map(range.upperBound, through: changes, staysBefore: true), lower)
        }
        let added = document.lines.count - countBefore
        // After a second edit the first one is no longer where it was.
        rebuiltLines = staleLines == nil ? document.lineIndices(in: Range(editedRange)) : nil
        staleLines = staleLines.map { min($0.lowerBound, lines.lowerBound)..<max($0.upperBound + max(added, 0), lines.upperBound) } ?? lines
    }

    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard range.length > 0, range.location < document.count else { return nil }
        let index = document.lineIndex(at: range.location)
        let line = document.lines[index]
        guard line.start == range.location, line.length == range.length else {
            hasMissedLine = true
            return nil
        }
        let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        let lineRange = line.start..<line.end
        var styler = ParagraphStyler(theme: theme, pictures: pictures, imageURL: hooks.imageURL, width: container.size.width)
        styler.isOpen = openLine == index
        styler.titlesFirstLine = titlesFirstLine
        styler.isSettling = settling?.line == index
        styler.matches = finder.matches(in: lineRange)
        styler.currentMatch = finder.currentMatch.flatMap { $0.overlaps(lineRange) ? $0 : nil }
        if line.isTable { styler.columns = columns(around: index) }
        styler.style(text, line: index, of: document)
        return NSTextParagraph(attributedString: text)
    }

    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation, in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0,
              let box = text.attribute(.editorDecoration, at: 0, effectiveRange: nil) as? DecorationBox else {
            return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
        return EditorFragment(textElement: textElement, range: textElement.elementRange, decoration: box.decoration)
    }

    private func textRange(_ range: Range<Int>) -> NSTextRange? {
        let start = content.documentRange.location
        guard let lower = content.location(start, offsetBy: range.lowerBound), let upper = content.location(start, offsetBy: range.upperBound)
        else { return nil }
        return NSTextRange(location: lower, end: upper)
    }

    /// The place of some characters, in the coordinates of the text view.
    private func frame(of range: Range<Int>) -> CGRect? {
        guard let textRange = textRange(range) else { return nil }
        layout.ensureLayout(for: textRange)
        var frame: CGRect?
        layout.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, segment, _, _ in
            frame = segment
            return false
        }
        let origin = textView.textContainerOrigin
        return frame?.offsetBy(dx: origin.x, dy: origin.y)
    }
}

extension EditorEngine: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) { textChanged() }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateOpenLine()
        if !isTyping { updatePopup() }
        updateStrip()
        publish()
    }
}

// MARK: - Keys

extension EditorEngine {
    /// - Returns: true when the character was handled and must not be inserted again.
    func willType(_ text: String, replacing range: NSRange) -> Bool {
        guard textView.isEditable, !textView.hasMarkedText(), range.location == NSNotFound || range == textView.selectedRange() else { return false }
        isTyping = true
        if let edit = TypingRules.insert(text, in: document, selection: selection) {
            apply(edit)
            didType(text, isComposed: false)
            return true
        }
        if undoGrouping.startsNewStep(typing: text, at: ProcessInfo.processInfo.systemUptime) { history.close() }
        return false
    }

    /// An input method starts to write.
    func willCompose() {
        if undoGrouping.startsNewStep(typing: "", at: ProcessInfo.processInfo.systemUptime) { history.close() }
    }

    /// - Parameter isComposed: the character came out of an input method, as accent keys do with quotes.
    func didType(_ text: String, isComposed: Bool) {
        isTyping = true
        defer { isTyping = false }
        if isComposed, !textView.hasMarkedText(), textView.isEditable, selection.isEmpty,
           let edit = TypingRules.complete(text, in: document, caret: selection.lowerBound) {
            apply(edit)
        }
        if text == "/", SlashTrigger.opens(in: document, caret: selection.lowerBound) { slashStart = selection.lowerBound - 1 }
        updatePopup()
    }

    /// Runs an edit rule. - Returns: false when it does not apply and the key does what it always does.
    func edit(reveals: Bool = true, _ rule: (MarkdownDocument, Range<Int>) -> TextEdit?) -> Bool {
        guard textView.isEditable, !textView.hasMarkedText(), let edit = rule(document, selection) else { return false }
        isTyping = true
        defer { isTyping = false }
        apply(edit, reveals: reveals)
        return true
    }

    func shift(deeper: Bool) -> Bool {
        edit { document, selection in
            if selection.isEmpty || document.line(at: selection.lowerBound).isTable,
               let cell = TableEditing.moveToCell(in: document, caret: selection.upperBound, backwards: !deeper) { return cell }
            return ListEditing.shift(in: document, selection: selection, deeper: deeper)
        }
    }

    /// Esc closes one thing at a time. - Returns: false when there was nothing to close.
    func cancel() -> Bool {
        if model.popup != nil {
            dismissedLink = LinkTrigger.query(in: document, caret: selection.lowerBound)?.start
            closePopup()
            return true
        }
        if answerMark(accepts: false) { return true }
        if model.isFinding {
            closeFind()
            return true
        }
        return false
    }

    func perform(_ shortcut: EditorShortcut) {
        switch shortcut {
        case .format(let command): perform(command)
        case .cut: textView.cut(nil)
        case .copy: textView.copy(nil)
        case .paste: textView.paste(nil)
        case .pasteAsPlainText: textView.pasteAsPlainText(nil)
        case .selectAll: textView.selectAll(nil)
        case .undo: undo()
        case .redo: redo()
        case .findNext: if model.isFinding { moveMatch(by: 1) } else { openFind() }
        case .findPrevious: if model.isFinding { moveMatch(by: -1) } else { openFind() }
        case .activate: activateLine()
        }
    }

    /// Checks the task of the line, or opens the link at the caret.
    private func activateLine() {
        let position = selection.lowerBound
        if let link = document.link(at: position), let target = document.target(of: link) { return open(target) }
        toggleTask(at: document.lineIndex(at: position), reveals: true)
    }
}

// MARK: - Commands

extension EditorEngine: EditorCommandTarget {
    func perform(_ command: EditorCommand) {
        if command == .find { return openFind() }
        guard textView.isEditable else { return }
        finishComposing()
        if let edit = edit(for: command) { apply(edit) }
        focus()
    }

    private func edit(for command: EditorCommand) -> TextEdit? {
        let selection = selection
        return switch command {
        case .heading(let level): BlockFormatting.setHeading(level, in: document, selection: selection)
        case .bold: InlineFormatting.toggle(.bold, in: document, selection: selection)
        case .italic: InlineFormatting.toggle(.italic, in: document, selection: selection)
        case .strikethrough: InlineFormatting.toggle(.strikethrough, in: document, selection: selection)
        case .code: InlineFormatting.toggle(.code, in: document, selection: selection)
        case .codeBlock: BlockFormatting.toggleCodeBlock(in: document, selection: selection)
        case .quote: BlockFormatting.toggleQuote(in: document, selection: selection)
        case .divider: BlockFormatting.insertDivider(in: document, selection: selection)
        case .table: BlockFormatting.insertTable(columns: [L("Coluna 1", "Column 1"), L("Coluna 2", "Column 2")], in: document, selection: selection)
        case .bulletList: BlockFormatting.toggleList(.bullet, in: document, selection: selection)
        case .numberedList: BlockFormatting.toggleList(.numbered, in: document, selection: selection)
        case .taskList: BlockFormatting.toggleList(.task, in: document, selection: selection)
        case .link: BlockFormatting.link(in: document, selection: selection)
        case .indent: ListEditing.shift(in: document, selection: selection, deeper: true)
        case .outdent: ListEditing.shift(in: document, selection: selection, deeper: false)
        case .find: nil
        }
    }

    func undo() { travel { $0.undo() } }
    func redo() { travel { $0.redo() } }

    private func travel(_ step: (inout EditHistory) -> EditHistory.Move?) {
        guard textView.isEditable else { return }
        finishComposing()
        closePopup()
        guard let move = step(&history) else { return }
        isRecording = false
        defer { isRecording = true }
        _ = write(move.edit, reveals: move.reveals)
        undoGrouping.reset()
        publish()
    }

    func focus() { textView.takeFocus() }

    func replaceSelection(with markdown: String) {
        finishComposing()
        apply(PasteRules.plainEdit(pasting: markdown, in: document, selection: selection))
    }

    func replaceAll(with markdown: String) {
        finishComposing()
        var edit = TextEdit.difference(from: document.units, to: Array(markdown.utf16), selection: 0..<0)
        guard edit.changesText else { return }
        // At the end of what was added, or at the start of what was written again, which is where to read from.
        let caret = edit.range.lowerBound + (edit.range.isEmpty ? edit.replacement.count : 0)
        edit.selection = caret..<caret
        apply(edit)
    }

    /// Accepts what an input method is still composing.
    private func finishComposing() {
        guard textView.hasMarkedText() else { return }
        textView.unmarkText()
        textView.inputContext?.discardMarkedText()
    }
}

// MARK: - Pointer

extension EditorEngine {
    enum ClickAction {
        case toggleTask(line: Int)
        case open(EditorLinkTarget)
    }

    /// What a click would do besides moving the caret.
    func action(at point: CGPoint, isCommand: Bool) -> ClickAction? {
        let origin = textView.textContainerOrigin
        let point = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layout.textLayoutFragment(for: point), let start = fragment.textElement?.elementRange?.location else { return nil }
        let position = content.offset(from: content.documentRange.location, to: start)
        guard position >= 0, position <= document.count else { return nil }
        let index = document.lineIndex(at: position)
        if let box = (fragment as? EditorFragment)?.boxFrame, box.insetBy(dx: -5, dy: -5).contains(point) {
            return textView.isEditable ? .toggleTask(line: index) : nil
        }
        guard LinkClick.opens(isCommand: isCommand, isEditable: textView.isEditable, caretLine: caretLine, line: index) else { return nil }
        let frame = fragment.layoutFragmentFrame
        let inside = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        guard let row = fragment.textLineFragments.first(where: { $0.typographicBounds.contains(inside) }) else { return nil }
        let bounds = row.typographicBounds
        let character = position + row.characterIndex(for: CGPoint(x: inside.x - bounds.minX, y: inside.y - bounds.minY))
        guard character < document.count, let link = document.link(at: character), let target = document.target(of: link) else { return nil }
        return canOpen(target) ? .open(target) : nil
    }

    func perform(_ action: ClickAction) {
        switch action {
        case .toggleTask(let line): toggleTask(at: line, reveals: false)
        case .open(let target): open(target)
        }
    }

    private func canOpen(_ target: EditorLinkTarget) -> Bool {
        switch target {
        case .web(let url): LinkPolicy.allows(url)
        case .note(let title): !title.isEmpty
        }
    }

    private func open(_ target: EditorLinkTarget) {
        if canOpen(target) { hooks.open(target) }
    }
}

// MARK: - Paste and drop

extension EditorEngine {
    /// - Returns: false when there is nothing here that a note can hold.
    @discardableResult
    func insert(from pasteboard: NSPasteboard, isPlain: Bool = false) -> Bool {
        guard textView.isEditable else { return false }
        finishComposing()
        closePopup()
        if !isPlain {
            let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            let images = files.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
            if storesImages, !images.isEmpty {
                insertImages(at: images)
                return true
            }
            if !files.isEmpty { return false }
        }
        let text = pasteboard.string(forType: .string) ?? ""
        let hasStyledText = pasteboard.availableType(from: [.html, .rtf]) != nil
        if !isPlain, PasteRules.isPictureFirst(text: text, hasStyledText: hasStyledText), insertImage(from: pasteboard) { return true }
        guard !text.isEmpty else { return false }
        let edit = isPlain
            ? PasteRules.plainEdit(pasting: text, in: document, selection: selection)
            : PasteRules.edit(pasting: text, html: pasteboard.string(forType: .html), in: document, selection: selection)
        apply(edit)
        return true
    }

    var storesImages: Bool { hooks.saveImage != nil }

    private func insertImage(from pasteboard: NSPasteboard) -> Bool {
        let types: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType("public.jpeg"), .tiff]
        guard storesImages, let data = types.lazy.compactMap({ pasteboard.data(forType: $0) }).first else { return false }
        if ImageReader.isStorable(data) { return insertImage(data) }
        Task { [weak self] in
            if let image = await ImageReader.converted(data) { self?.insertImage(image) }
        }
        return true
    }

    private func insertImages(at files: [URL]) {
        Task { [weak self] in
            for file in files {
                guard let data = await ImageReader.data(at: file) else { continue }
                self?.insertImage(data)
            }
        }
    }

    @discardableResult
    private func insertImage(_ data: Data) -> Bool {
        guard textView.isEditable, let path = hooks.saveImage?(data) else { return false }
        insertImage(path: path)
        return true
    }

    /// Something may have been typed since the image was asked for.
    private func insertImage(path: String) {
        finishComposing()
        apply(BlockFormatting.insertImage(path: path, in: document, selection: selection))
    }
}

// MARK: - Lists next to the caret

extension EditorEngine {
    /// Opens, filters or closes the list for what is before the caret.
    private func updatePopup() {
        // An accent on its way must not close the list it filters.
        guard !textView.hasMarkedText() else { return }
        guard textView.isEditable, selection.isEmpty else { return closePopup() }
        let caret = selection.lowerBound
        if let start = slashStart {
            guard let query = SlashTrigger.query(in: document, start: start, caret: caret) else { return closePopup() }
            var hidden: Set<SlashEntry> = []
            if hooks.pickImage == nil { hidden.insert(.image) }
            if hooks.linkSuggestions == nil { hidden.insert(.noteLink) }
            let entries = SlashEntry.filter(query.text, actions: hooks.slashActions, without: hidden).map(EditorPopup.Item.slash)
            return show(entries, kind: .slash, at: start)
        }
        guard let query = LinkTrigger.query(in: document, caret: caret) else {
            dismissedLink = nil
            return closePopup()
        }
        // Moving the caret into a link that is already there does not open anything.
        guard isTyping || model.popup?.kind == .links, dismissedLink != query.start else { return }
        suggest(query)
    }

    private func suggest(_ query: TriggerQuery) {
        guard let linkSuggestions = hooks.linkSuggestions else { return }
        suggestionTask?.cancel()
        suggestionTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let notes = await linkSuggestions(query.text)
            guard !Task.isCancelled, let self else { return }
            var items = notes.prefix(8).map(EditorPopup.Item.note)
            let title = query.text.trimmingCharacters(in: .whitespaces)
            if !title.isEmpty, !notes.contains(where: { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }) {
                items.append(.newNote(title))
            }
            show(items, kind: .links, at: query.start)
        }
    }

    private func show(_ items: [EditorPopup.Item], kind: EditorPopup.Kind, at start: Int) {
        guard !items.isEmpty, let anchor = anchor(at: start) else {
            model.popup = nil
            return
        }
        var popup = EditorPopup(kind: kind, items: items, anchor: anchor)
        // The same entry stays highlighted while the list grows around it, but typing goes back to the best match.
        if let old = model.popup, old.kind == kind, old.items.map(\.id) == popup.items.map(\.id) { popup.highlighted = old.highlighted }
        if model.popup == nil { restingPointer = NSEvent.mouseLocation }
        model.popup = popup
        updateStrip()
        announce(popup)
    }

    func closePopup() {
        slashStart = nil
        suggestionTask?.cancel()
        if model.popup != nil { model.popup = nil }
    }

    /// Keeps the list next to its character while the text scrolls.
    private func movePopup() {
        guard model.popup != nil else { return }
        let start = slashStart ?? LinkTrigger.query(in: document, caret: selection.lowerBound)?.start
        guard let start, let anchor = anchor(at: start) else { return closePopup() }
        if model.popup?.anchor != anchor { model.popup?.anchor = anchor }
    }

    /// From the top left corner of the visible text. `nil` when it is scrolled out of sight.
    private func anchor(at position: Int) -> CGRect? {
        guard let frame = frame(of: position..<position + 1) else { return nil }
        let visible = scrollView.contentView.bounds
        guard frame.maxY > visible.minY, frame.minY < visible.maxY else { return nil }
        return frame.offsetBy(dx: -visible.minX, dy: -visible.minY)
    }

    /// - Returns: false when no list is open.
    func movePopup(by step: Int) -> Bool {
        guard model.popup != nil else { return false }
        restingPointer = NSEvent.mouseLocation
        model.popup?.move(by: step)
        if let popup = model.popup { announce(popup) }
        return true
    }

    /// The pointer went over a row. One that is only resting there does not take the highlight from the keyboard.
    func highlight(_ index: Int) {
        guard NSEvent.mouseLocation != restingPointer, let popup = model.popup, popup.items.indices.contains(index),
              popup.highlighted != index else { return }
        model.popup?.highlighted = index
    }

    func chooseHighlighted() -> Bool {
        guard let popup = model.popup, popup.items.indices.contains(popup.highlighted) else { return false }
        choose(popup.items[popup.highlighted])
        return true
    }

    func choose(_ item: EditorPopup.Item) {
        let caret = selection.lowerBound
        switch item {
        case .slash(let entry):
            guard let start = slashStart, let query = SlashTrigger.query(in: document, start: start, caret: caret) else { return closePopup() }
            closePopup()
            apply(TextEdit(query.range, [], selection: start..<start))
            perform(entry)
        case .note(let note): link(to: note.title, caret: caret)
        case .newNote(let title): link(to: title, caret: caret)
        }
    }

    private func link(to title: String, caret: Int) {
        guard let query = LinkTrigger.query(in: document, caret: caret) else { return closePopup() }
        closePopup()
        apply(LinkTrigger.edit(linking: title, for: query))
    }

    private func perform(_ entry: SlashEntry) {
        switch entry {
        case .command(let command): perform(command)
        case .date: apply(BlockFormatting.insertInline(SlashEntry.dateText(.now), in: document, selection: selection))
        case .noteLink:
            isTyping = true
            defer { isTyping = false }
            let caret = selection.lowerBound
            apply(TextEdit(caret..<caret, "[[]]", selection: caret + 2..<caret + 2))
        case .image:
            Task { [weak self, hooks] in
                guard let path = await hooks.pickImage?(), let self else { return }
                insertImage(path: path)
                focus()
            }
        case .action(let action): hooks.performSlashAction(action.id)
        }
    }

    /// The focus stays in the text, so VoiceOver has to be told what is highlighted.
    private func announce(_ popup: EditorPopup) {
        guard popup.items.indices.contains(popup.highlighted) else { return }
        NSAccessibility.post(element: textView, notification: .announcementRequested, userInfo: [
            .announcement: popup.items[popup.highlighted].title, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

// MARK: - Find

extension EditorEngine {
    func openFind() {
        closePopup()
        let selected = selection.isEmpty ? "" : document.units.string(selection)
        if !selected.isEmpty, selected.count <= 200, !selected.contains(where: \.isNewline) { model.findQuery = selected }
        model.isFinding = true
        model.findRequests += 1
        updateStrip()
        search()
    }

    func closeFind() {
        findTask?.cancel()
        let match = finder.currentMatch
        model.isFinding = false
        model.isReplacing = false
        showMatches { $0 = TextFinder() }
        focus()
        // The caret goes to what was found.
        if let match { select(match) }
    }

    func search() {
        guard model.isFinding else { return }
        let position = finder.currentMatch?.lowerBound ?? selection.lowerBound
        showMatches { $0.search(model.findQuery, in: document.text, from: position) }
        revealMatch()
    }

    func moveMatch(by step: Int) {
        showMatches { $0.move(by: step) }
        revealMatch()
    }

    func replaceMatch() {
        guard let edit = finder.replacingCurrent(with: model.replacement) else { return }
        apply(edit)
        showMatches { $0.search(model.findQuery, in: document.text, from: edit.selection.lowerBound) }
        revealMatch()
    }

    func replaceAllMatches() {
        guard let edit = finder.replacingAll(with: model.replacement, in: document.units, selection: selection) else { return }
        apply(edit)
        search()
    }

    /// The text changed under the search. The positions are only right again after a new one.
    private func searchLater() {
        guard model.isFinding else { return }
        finder.clear()
        isSearchStale = true
        findTask?.cancel()
        findTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, model.isFinding else { return }
            let position = selection.lowerBound
            showMatches { $0.search(model.findQuery, in: document.text, from: position) }
        }
    }

    /// Changes the search and redraws the lines with an old or a new match.
    private func showMatches(_ change: (inout TextFinder) -> Void) {
        let old = finder
        change(&finder)
        model.matchNumber = finder.current.map { $0 + 1 } ?? 0
        model.matchCount = finder.matches.count
        if isSearchStale {
            isSearchStale = false
            return refresh(0..<document.lines.count)
        }
        for range in finder.changes(since: old) {
            let lines = document.lineIndices(in: range.clamped(to: 0..<document.count))
            refresh(lines.lowerBound..<lines.upperBound + 1)
        }
    }

    private func revealMatch() {
        if let match = finder.currentMatch { textView.scrollRangeToVisible(match.nsRange) }
    }
}

// MARK: - Strips over the text

extension EditorEngine {
    /// The buttons that appear next to selected text, once the person has stopped selecting.
    private func updateStrip() {
        guard isStripWanted else {
            stripTask?.cancel()
            stripTask = nil
            if model.selectionFrame != nil { model.selectionFrame = nil }
            return
        }
        if model.selectionFrame != nil { return placeStrips() }
        guard stripTask == nil else { return }
        stripTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self else { return }
            stripTask = nil
            if isStripWanted { model.selectionFrame = frame(around: selection) }
        }
    }

    private var isStripWanted: Bool {
        textView.isEditable && hasFocus && !selection.isEmpty && !isTracking && !textView.hasMarkedText()
            && model.popup == nil && !model.isFinding && marking == nil
    }

    /// Keeps everything that floats next to its text while it scrolls or changes.
    private func placeStrips() {
        if model.selectionFrame != nil, isStripWanted {
            let frame = frame(around: selection)
            if model.selectionFrame != frame { model.selectionFrame = frame }
        } else if model.selectionFrame == nil, isStripWanted {
            // It comes back when its text does.
            updateStrip()
        }
        if marking != nil { placeMarking() }
    }

    /// The first and the last character of a stretch of text, from the top left corner of the visible text.
    private func ends(of range: Range<Int>) -> (first: CGRect, last: CGRect)? {
        guard !range.isEmpty, range.upperBound <= document.count, let first = frame(of: range.lowerBound..<range.lowerBound + 1),
              let last = frame(of: range.upperBound - 1..<range.upperBound) else { return nil }
        let visible = scrollView.contentView.bounds
        return (first.offsetBy(dx: -visible.minX, dy: -visible.minY), last.offsetBy(dx: -visible.minX, dy: -visible.minY))
    }

    /// `nil` when it is scrolled out of sight.
    private func frame(around range: Range<Int>) -> CGRect? {
        guard let ends = ends(of: range) else { return nil }
        let visible = scrollView.contentView.bounds.size
        let frame = TextRows.rects(first: ends.first, last: ends.last, width: visible.width).reduce(ends.first) { $0.union($1) }
        return frame.maxY > 0 && frame.minY < visible.height ? frame : nil
    }

    func mark(_ mark: EditorMark?) {
        switch mark {
        case nil:
            guard marking != nil else { return }
            marking = nil
        case .chosen?:
            marking = (.chosen, selection.isEmpty ? nil : selection)
        case .working?:
            marking = (.working, marking?.range ?? (selection.isEmpty ? nil : selection))
        case .changed?:
            marking = (.changed, lastWritten.map { document.units.wholeWords($0.clamped(to: 0..<document.count)) })
        }
        placeMarking()
        updateStrip()
    }

    private func placeMarking() {
        guard let marking else {
            if model.marking != nil { model.marking = nil }
            if controller?.markFrame != nil { controller?.markFrame = nil }
            return
        }
        var rects: [CGRect]?
        var frame: CGRect?
        if let range = marking.range?.clamped(to: 0..<document.count) {
            frame = self.frame(around: range)
            rects = ends(of: range).map { TextRows.rects(first: $0.first, last: $0.last, width: scrollView.contentView.bounds.width) } ?? []
        } else if marking.mark == .chosen {
            rects = []
        }
        let shown = EditorMarking(mark: marking.mark, rects: rects)
        if model.marking != shown { model.marking = shown }
        if controller?.markFrame != frame { controller?.markFrame = frame }
    }

    /// Tab and Esc answer what the strip over the text asks. - Returns: false when it asks nothing.
    func answerMark(accepts: Bool) -> Bool {
        guard let mark = marking?.mark, mark == .changed || mark == .working && !accepts, let answer = hooks.answerMark else { return false }
        answer(accepts)
        return true
    }
}

// MARK: - Ticks

extension EditorEngine {
    private func toggleTask(at index: Int, reveals: Bool) {
        if settling != nil { finishTick() }
        if document.lines[index].item?.isDone == false, !reducesMotion, textView.isEditable, let box = boxFrame(ofLine: index) {
            settling = (index, document.lines.count)
            show(EditorTick(number: (model.tick?.number ?? 0) + 1, frame: box, offset: scrollView.contentView.bounds.minY))
        }
        _ = edit(reveals: reveals) { ListEditing.toggleTask(at: index, in: $0, selection: $1) }
    }

    /// Draws the tick over its ring. Then the text has it, and nothing moves any more.
    private func show(_ tick: EditorTick) {
        model.tick = tick
        guard tick.moment == nil else { return }
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            if !Task.isCancelled { self?.finishTick() }
        }
    }

    private func finishTick() {
        tickTask?.cancel()
        if let settling {
            self.settling = nil
            // Nobody knows where the line went when others came or left.
            refresh(settling.count == document.lines.count ? settling.line..<settling.line + 1 : 0..<document.lines.count)
        }
        model.tick = nil
    }

    private func boxFrame(ofLine index: Int) -> CGRect? {
        guard let start = content.location(content.documentRange.location, offsetBy: document.lines[index].start),
              let box = (layout.textLayoutFragment(for: start) as? EditorFragment)?.boxFrame else { return nil }
        let origin = textView.textContainerOrigin
        let visible = scrollView.contentView.bounds
        return box.offsetBy(dx: origin.x - visible.minX, dy: origin.y - visible.minY)
    }
}

// MARK: - Snapshots

extension EditorEngine {
    /// Opens what a snapshot shows.
    func stage(_ staging: EditorStaging) async {
        // Lists are placed next to their character, which needs a size first.
        for _ in 0..<20 where scrollView.contentView.bounds.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        switch staging {
        case .typed(let text):
            guard let found = range(of: text) else { return }
            isStaged = true
            textView.setSelectedRange(NSRange(location: found.upperBound, length: 0))
            if text.hasPrefix("/") { slashStart = found.lowerBound }
            isTyping = true
            updatePopup()
            isTyping = false
        case .writing(let text):
            isStaged = true
            textView.setSelectedRange(NSRange(location: range(of: text)?.upperBound ?? document.count, length: 0))
            updateOpenLine()
        case .selected(let text):
            guard let found = range(of: text) else { return }
            isStaged = true
            textView.setSelectedRange(found.nsRange)
            updateStrip()
        case .marked(let text, let mark):
            if let found = text.flatMap(range(of:)) { textView.setSelectedRange(found.nsRange) }
            lastWritten = selection
            self.mark(mark)
            // What was changed is not selected any more, and two tints would show.
            if mark == .changed { textView.setSelectedRange(NSRange(location: selection.upperBound, length: 0)) }
        case .ticking(let text, let moment):
            guard let found = range(of: text) else { return }
            let index = document.lineIndex(at: found.lowerBound)
            settling = (index, document.lines.count)
            refresh(index..<index + 1)
            if let box = boxFrame(ofLine: index) { show(EditorTick(number: 1, frame: box, offset: 0, moment: moment)) }
        case .finding(let words, let isReplacing):
            model.findQuery = words
            model.isReplacing = isReplacing
            openFind()
        case .scrolledToEnd:
            // Pictures take no space until they are read.
            try? await Task.sleep(for: .milliseconds(400))
            growToText()
            textView.scrollRangeToVisible(NSRange(location: document.count, length: 0))
            textView.scroll(NSPoint(x: 0, y: textView.frame.height))
        }
    }

    private func range(of text: String) -> Range<Int>? {
        let found = (document.text as NSString).range(of: text)
        return found.location == NSNotFound ? nil : Range(found)
    }
}
