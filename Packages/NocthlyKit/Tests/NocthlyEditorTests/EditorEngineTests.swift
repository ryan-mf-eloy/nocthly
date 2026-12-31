#if os(macOS)
import AppKit
import ImageIO
import NocthlyCore
import Testing
import UniformTypeIdentifiers
@testable import NocthlyEditor

/// The real text view, in a window that is never shown.
@MainActor
private final class Bench {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
    let model = EditorModel()
    let controller = EditorController()
    let engine: EditorEngine
    var hooks = EditorHooks()
    var isEditable = true
    var titlesFirstLine = false
    var hasKeyboard = true
    var text: String { didSet { if text != oldValue { update() } } }
    var view: EditorTextView { engine.textView }

    init(_ text: String = "") {
        engine = EditorEngine(model: model)
        self.text = text
        window.isReleasedWhenClosed = false
        engine.scrollView.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        engine.textView.frame = engine.scrollView.bounds
        window.contentView = engine.scrollView
        update()
        window.makeFirstResponder(view)
    }

    func update() {
        engine.update(
            text: text, controller: controller, fontSize: 15, isEditable: isEditable, label: "Nota", hooks: hooks,
            titlesFirstLine: titlesFirstLine, hasKeyboard: hasKeyboard
        ) { [weak self] in self?.text = $0 }
    }

    func type(_ text: String) {
        for character in text {
            if character == "\n" { view.insertNewline(nil) } else { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    func moveCaret(to position: Int) { view.setSelectedRange(NSRange(location: position, length: 0)) }

    func fontSize(at position: Int) -> CGFloat? { (shown(.font, at: position) as? NSFont)?.pointSize }

    func fragment(at position: Int) -> NSTextLayoutFragment? {
        guard let layout = view.textLayoutManager, let content = layout.textContentManager,
              let location = content.location(content.documentRange.location, offsetBy: position) else { return nil }
        layout.ensureLayout(for: content.documentRange)
        return layout.textLayoutFragment(for: location)
    }

    /// What the screen shows for a position, or `nil` when there is no text there.
    func shown(_ key: NSAttributedString.Key, at position: Int) -> Any? {
        guard let content = view.textLayoutManager?.textContentManager,
              let location = content.location(content.documentRange.location, offsetBy: position),
              let fragment = view.textLayoutManager?.textLayoutFragment(for: location),
              let paragraph = fragment.textElement as? NSTextParagraph, let start = paragraph.elementRange?.location else { return nil }
        let index = content.offset(from: start, to: location)
        guard index < paragraph.attributedString.length else { return nil }
        return paragraph.attributedString.attribute(key, at: index, effectiveRange: nil)
    }
}

/// The parts of a text that are styled again.
@MainActor
private final class Edits: NSObject {
    var ranges: [NSRange] = []

    init(of storage: NSTextStorage) {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: NSTextStorage.didProcessEditingNotification, object: storage)
    }

    func touch(_ range: NSRange) -> Bool { ranges.contains { NSIntersectionRange($0, range).length > 0 } }

    func stop() { NotificationCenter.default.removeObserver(self) }

    @objc private func changed(_ notification: Notification) {
        if let storage = notification.object as? NSTextStorage { ranges.append(storage.editedRange) }
    }
}

@MainActor
struct EditorEngineTests {
    @Test func staysInTextKit2() {
        let bench = Bench("# Oi\n\n- [ ] a\n\n```swift\nlet a = 1\n```\n")
        bench.type("texto **b** ")
        bench.engine.perform(.table)
        #expect(bench.view.textLayoutManager != nil)
    }

    @Test func theStoredTextStaysPlain() throws {
        let bench = Bench("# Oi\n**b**")
        let storage = try #require(bench.view.textStorage)
        #expect(storage.string == "# Oi\n**b**")
        var fonts: Set<CGFloat> = []
        storage.enumerateAttribute(.font, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if let font = value as? NSFont { fonts.insert(font.pointSize) }
        }
        #expect(fonts == [15])
        let shown = try #require(bench.shown(.font, at: 2) as? NSFont)
        #expect(shown.pointSize == 21)
    }

    @Test func typingWritesMarkdown() {
        let bench = Bench()
        bench.type("- [ ] um\ndois\n\n**forte** e (a)")
        #expect(bench.text == "- [ ] um\n- [ ] dois\n**forte** e (a)")
    }

    @Test func eachKeyChangesWhatIsShown() throws {
        let bench = Bench("um\n")
        bench.moveCaret(to: 0)
        bench.type("# ")
        #expect((bench.shown(.font, at: 3) as? NSFont)?.pointSize == 21)
        bench.view.deleteBackward(nil)
        #expect((bench.shown(.font, at: 0) as? NSFont)?.pointSize == 15)
    }

    @Test func aFenceRestylesTheLinesBelow() {
        let bench = Bench("a\n# b")
        #expect((bench.shown(.font, at: 4) as? NSFont)?.pointSize == 21)
        bench.moveCaret(to: 0)
        bench.engine.replaceSelection(with: "```\n")
        #expect((bench.shown(.font, at: 8) as? NSFont)?.pointSize == 13)
    }

    // MARK: - Markdown that only shows while it is edited

    @Test func marksOnlyShowInTheLineOfTheCaret() {
        let bench = Bench("**a** x\n**b** y")
        bench.moveCaret(to: 6)
        #expect(bench.fontSize(at: 0) == 15 && bench.fontSize(at: 8).map { $0 < 1 } == true)
        bench.moveCaret(to: 14)
        #expect(bench.fontSize(at: 0).map { $0 < 1 } == true && bench.fontSize(at: 8) == 15)
        #expect(bench.view.string == "**a** x\n**b** y" && !bench.controller.canUndo)
        // The words keep their size in both.
        #expect(bench.fontSize(at: 2) == 15 && bench.fontSize(at: 10) == 15)
    }

    @Test func marksGoAwayWithTheKeyboard() async throws {
        let bench = Bench("**a** x")
        bench.moveCaret(to: 6)
        #expect(bench.fontSize(at: 0) == 15)
        bench.hasKeyboard = false
        bench.update()
        for _ in 0..<5_000 where bench.fontSize(at: 0) == 15 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.fontSize(at: 0).map { $0 < 1 } == true)
    }

    @Test func selectingDoesNotShowMarks() {
        let bench = Bench("**a** x\nb")
        bench.moveCaret(to: 9)
        bench.view.setSelectedRange(NSRange(location: 2, length: 1))
        #expect(bench.fontSize(at: 0).map { $0 < 1 } == true)
        // They stay when they already show.
        bench.moveCaret(to: 6)
        bench.view.setSelectedRange(NSRange(location: 2, length: 1))
        #expect(bench.fontSize(at: 0) == 15)
    }

    @Test func returnClosesTheLineAboveAndOpensTheNewOne() {
        let bench = Bench("**a**")
        bench.moveCaret(to: 5)
        bench.type("\n**b**")
        #expect(bench.text == "**a**\n**b**")
        #expect(bench.fontSize(at: 0).map { $0 < 1 } == true && bench.fontSize(at: 6) == 15)
    }

    @Test func aShortFirstLineIsTheTitle() {
        let bench = Bench()
        bench.titlesFirstLine = true
        bench.update()
        bench.type("Ideias\ntexto")
        #expect(bench.text == "Ideias\ntexto")
        #expect(bench.fontSize(at: 0) == 21 && bench.fontSize(at: 8) == 15)
        let long = Bench(String(repeating: "a", count: ParagraphStyler.longestTitle + 1))
        long.titlesFirstLine = true
        long.update()
        #expect(long.fontSize(at: 0) == 15)
    }

    // MARK: - Strips over the text

    @Test func buttonsComeToASelectionAndLeaveWithIt() async throws {
        let bench = Bench("um dois três")
        bench.view.setSelectedRange(NSRange(location: 3, length: 4))
        #expect(bench.model.selectionFrame == nil)
        for _ in 0..<5_000 where bench.model.selectionFrame == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.model.selectionFrame != nil)
        bench.engine.openFind()
        #expect(bench.model.selectionFrame == nil)
    }

    @Test func aRequestRemembersItsTextAndShowsWhatChanged() {
        let bench = Bench("um dois três")
        bench.view.setSelectedRange(NSRange(location: 3, length: 4))
        bench.controller.mark(.chosen)
        #expect(bench.controller.markFrame != nil)
        bench.controller.mark(.working)
        #expect(bench.model.marking?.rects?.count == 1)
        bench.controller.replaceSelection(with: "2")
        bench.controller.mark(.changed)
        #expect(bench.text == "um 2 três" && bench.controller.markFrame != nil)
        bench.controller.mark(nil)
        #expect(bench.model.marking == nil && bench.controller.markFrame == nil)
    }

    @Test func workOnTheWholeTextMarksAllOfIt() {
        let bench = Bench("um dois")
        bench.moveCaret(to: 0)
        bench.controller.mark(.working)
        #expect(bench.model.marking == EditorMarking(mark: .working, rects: nil) && bench.controller.markFrame == nil)
    }

    @Test func tabAndEscAnswerWhatWasChanged() {
        let bench = Bench("um")
        var answers: [Bool] = []
        bench.hooks.answerMark = { answers.append($0) }
        bench.update()
        bench.moveCaret(to: 2)
        bench.controller.mark(.working)
        #expect(bench.engine.cancel() && answers == [false])
        bench.type("!")
        bench.controller.mark(.changed)
        bench.view.insertTab(nil)
        #expect(answers == [false, true] && bench.text == "um!")
        #expect(bench.engine.cancel() && answers == [false, true, false])
        bench.controller.mark(nil)
        #expect(!bench.engine.cancel())
    }

    @Test func aTickIsDrawnAndThenBelongsToTheText() async throws {
        let bench = Bench("- [ ] a\n- [x] b")
        // On screen the ring is already drawn when it is clicked.
        _ = bench.fragment(at: 0)
        bench.engine.perform(.toggleTask(line: 0))
        #expect(bench.text == "- [x] a\n- [x] b" && bench.model.tick != nil)
        for _ in 0..<5_000 where bench.model.tick != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.model.tick == nil)
        bench.engine.perform(.toggleTask(line: 1))
        #expect(bench.text == "- [x] a\n- [ ] b" && bench.model.tick == nil)
    }

    @Test func undoAndRedoKeepTheSelection() {
        let bench = Bench("um dois")
        bench.view.setSelectedRange(NSRange(location: 3, length: 4))
        bench.engine.perform(.bold)
        #expect(bench.text == "um **dois**" && bench.view.selectedRange() == NSRange(location: 5, length: 4))
        bench.engine.undo()
        #expect(bench.text == "um dois" && bench.view.selectedRange() == NSRange(location: 3, length: 4))
        bench.engine.redo()
        #expect(bench.text == "um **dois**" && bench.view.selectedRange() == NSRange(location: 5, length: 4))
    }

    @Test func whatIsTypedCanBeUndone() {
        let bench = Bench("um")
        bench.moveCaret(to: 2)
        bench.type(" dois")
        bench.engine.undo()
        #expect(bench.text == "um" && bench.view.string == "um" && bench.view.selectedRange().location == 2)
        bench.engine.redo()
        #expect(bench.text == "um dois" && bench.view.selectedRange().location == 7)
        bench.view.deleteBackward(nil)
        bench.engine.undo()
        #expect(bench.text == "um dois")
    }

    @Test func anAccentIsUndoneWithItsWord() {
        let bench = Bench()
        let none = NSRange(location: NSNotFound, length: 0)
        bench.type("caf")
        bench.view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        bench.view.insertText("é", replacementRange: none)
        #expect(bench.text == "café")
        bench.engine.undo()
        #expect(bench.text.isEmpty)
    }

    @Test func replacingEverythingIsOneStep() {
        let bench = Bench("um\ndois")
        bench.controller.replaceAll(with: "três")
        #expect(bench.text == "três")
        bench.controller.undo()
        #expect(bench.text == "um\ndois")
    }

    @Test func aChangeFromOutsideKeepsTheCaretAndCannotBeUndone() {
        let bench = Bench("um\ndois")
        bench.moveCaret(to: 5)
        bench.text = "zero\num\ndois"
        #expect(bench.view.string == "zero\num\ndois")
        #expect(bench.view.selectedRange() == NSRange(location: 10, length: 0))
        bench.engine.undo()
        #expect(bench.view.string == "zero\num\ndois")
    }

    @Test func anAccentOnItsWayIsNotDisturbed() {
        let bench = Bench("**caf** ")
        bench.moveCaret(to: 5)
        let none = NSRange(location: NSNotFound, length: 0)
        bench.view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        #expect(bench.view.hasMarkedText() && bench.view.markedRange() == NSRange(location: 5, length: 1))
        bench.update()
        #expect(bench.view.hasMarkedText())
        bench.view.insertText("é", replacementRange: none)
        #expect(!bench.view.hasMarkedText())
        #expect(bench.text == "**café** ")
    }

    @Test func quotesFromAccentKeysAreAlsoPairs() {
        let bench = Bench()
        let none = NSRange(location: NSNotFound, length: 0)
        bench.view.setMarkedText("\"", selectedRange: NSRange(location: 1, length: 0), replacementRange: none)
        bench.view.insertText("\"", replacementRange: none)
        #expect(bench.text == "\"\"" && bench.view.selectedRange().location == 1)
    }

    @Test func slashMenuOpensFiltersAndWrites() {
        let bench = Bench()
        bench.hooks.pickImage = { nil }
        bench.hooks.linkSuggestions = { _ in [] }
        bench.update()
        bench.type("/")
        #expect(bench.model.popup?.items.count == SlashEntry.builtIn.count)
        bench.type("h2")
        #expect(bench.model.popup?.items.count == 1)
        bench.view.insertNewline(nil)
        #expect(bench.text == "## " && bench.model.popup == nil)
    }

    @Test func slashMenuLeavesOutWhatTheScreenCannotDo() {
        let bench = Bench()
        bench.type("/")
        #expect(bench.model.popup?.items.map(\.id).contains { [SlashEntry.image.id, SlashEntry.noteLink.id].contains($0) } == false)
    }

    @Test func checkingATaskDoesNotScroll() {
        let bench = Bench(String(repeating: "- [ ] tarefa\n", count: 300))
        bench.view.setFrameSize(NSSize(width: 600, height: 6000))
        bench.view.scroll(NSPoint(x: 0, y: 1200))
        let clip = bench.engine.scrollView.contentView
        #expect(clip.bounds.minY == 1200)
        bench.engine.perform(.toggleTask(line: 60))
        #expect(bench.text.contains("- [x] tarefa"))
        #expect(bench.view.selectedRange().location == 0)
        #expect(clip.bounds.minY == 1200)
    }

    @Test func aLongNoteIsNotCutWhenItOpens() async throws {
        let bench = Bench(String(repeating: "linha\n", count: 200))
        for _ in 0..<5_000 where bench.view.frame.height < 1_000 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.view.frame.height >= 1_000)
        #expect(bench.model.extent.bottomFade(length: 20) == 1)
    }

    /// It takes no space until it is read. The note then ended below the last place it could scroll to.
    @Test func aPictureThatArrivesLateMakesRoomForItself() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString).png")
        try #require(Self.png(width: 400, height: 240)).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let lines = String(repeating: "linha\n", count: 40)
        let plain = Bench(lines + "x\nfim")
        for _ in 0..<5_000 where plain.view.frame.height < 600 { try await Task.sleep(for: .milliseconds(10)) }

        let bench = Bench()
        bench.hooks.imageURL = { _ in file }
        bench.update()
        bench.text = lines + "![](a.png)\nfim"
        // The line of a picture has no height of its own, which takes back some of the 240.
        let height = plain.view.frame.height + 200
        for _ in 0..<5_000 where bench.view.frame.height < height { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.view.frame.height >= height)

        // The same picture at the end, with an empty line to go on writing: its space is there once, and the line is
        // as tall as any other.
        let end = lines + "![](a.png)\n"
        bench.text = lines
        for _ in 0..<5_000 where bench.view.frame.height > plain.view.frame.height { try await Task.sleep(for: .milliseconds(10)) }
        bench.text = end
        for _ in 0..<5_000 where bench.view.frame.height < height { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(bench.view.frame.height >= height)
        #expect(bench.view.frame.height <= plain.view.frame.height + 280)
        let last = bench.fragment(at: lines.utf16.count)?.textLineFragments.last
        #expect(last?.characterRange.length == 0)
        #expect(last.map { $0.typographicBounds.height >= 12 } == true)
    }

    /// What the assistant adds to the end of a note was below what is in sight, with its buttons over other text.
    @Test func whatIsAddedAtTheEndIsInSight() async throws {
        let lines = String(repeating: "linha\n", count: 60)
        let bench = Bench(lines)
        for _ in 0..<5_000 where bench.view.frame.height < 1_000 { try await Task.sleep(for: .milliseconds(10)) }
        let end = bench.text.utf16.count, new = Array(lines.utf16)
        bench.engine.apply(TextEdit(end..<end, new, selection: end + new.count..<end + new.count))
        let clip = bench.engine.scrollView.contentView
        for _ in 0..<5_000 where bench.view.frame.height < 2_000 || clip.bounds.maxY < bench.view.frame.height - 60 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(bench.view.frame.height >= 2_000)
        #expect(clip.bounds.maxY >= bench.view.frame.height - 60)
    }

    @Test func aNoteThatBecomesNarrowIsStillWhole() async throws {
        let bench = Bench(String(repeating: "palavra ", count: 2_000))
        for _ in 0..<5_000 where bench.view.frame.height < 1_000 { try await Task.sleep(for: .milliseconds(10)) }
        let height = bench.view.frame.height
        for width in stride(from: 580, through: 300, by: -20) { bench.engine.scrollView.setFrameSize(NSSize(width: width, height: 400)) }
        for _ in 0..<5_000 where bench.view.frame.height < height * 1.5 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.view.frame.height >= height * 1.5)
    }

    /// Where TextKit had only guessed, the end of a long note was too far down or too high.
    @Test func aVeryLongNoteEndsWhereItsTextDoes() async throws {
        let part = String(repeating: "palavra ", count: 60) + "\n# Título\n\n---\n```\nlet a = 1\n```\n- [ ] tarefa\n"
        let text = String(repeating: part, count: 45_000 / part.utf16.count + 1)
        let whole = Bench(text)
        let layout = try #require(whole.view.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        var end: CGFloat = 0
        layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: [.reverse, .ensuresLayout, .ensuresExtraLineFragment]) {
            end = $0.layoutFragmentFrame.maxY
            return false
        }
        let height = (end + whole.view.textContainerInset.height * 2).rounded(.up)

        let bench = Bench(text)
        for _ in 0..<5_000 where abs(bench.engine.scrollView.textHeight - height) > 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(abs(bench.engine.scrollView.textHeight - height) <= 1)
    }

    /// While the list beside the note folds there is a new width in every frame.
    @Test func aNewWidthOnlyStylesWhatDependsOnIt() throws {
        let table = "| uma célula comprida | outra célula comprida |\n|---|---|\n| c | d |\n"
        let bench = Bench("Oi!\n\n" + table + "\n![](a.png)\nfim!")
        _ = bench.fragment(at: 0)
        let content = try #require(bench.view.textLayoutManager?.textContentManager as? NSTextContentStorage)
        let edits = Edits(of: try #require(content.textStorage))
        defer { edits.stop() }
        let text = bench.text as NSString

        bench.engine.scrollView.setFrameSize(NSSize(width: 500, height: 400))
        #expect(edits.touch(text.range(of: "![](a.png)")))
        #expect(!edits.touch(text.range(of: "Oi")))
        #expect(!edits.touch(text.range(of: "célula")))
        #expect(!edits.touch(text.range(of: "fim")))

        // Too narrow for its columns now, so it goes back to being as it was typed.
        edits.ranges = []
        bench.engine.scrollView.setFrameSize(NSSize(width: 200, height: 400))
        #expect(edits.touch(text.range(of: "célula")))
        #expect(edits.touch(text.range(of: "| c | d |")))
        #expect(!edits.touch(text.range(of: "Oi")))
        #expect(!edits.touch(text.range(of: "fim")))

        // Also after something was written elsewhere.
        bench.moveCaret(to: 0)
        bench.type("x")
        edits.ranges = []
        bench.engine.scrollView.setFrameSize(NSSize(width: 500, height: 400))
        #expect(edits.touch((bench.text as NSString).range(of: "célula")))
    }

    private static func png(width: Int, height: Int) -> Data? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    @Test func theLineUnderARowIsBelowItsLetters() throws {
        let bench = Bench("| a | b |\n|---|---|\n| c | d |\n| e | f |\n\nx")
        bench.moveCaret(to: bench.text.utf16.count)
        for position in [2, 22] {
            let fragment = try #require(bench.fragment(at: position) as? EditorFragment), line = try #require(fragment.textLineFragments.first)
            let baseline = line.typographicBounds.minY + line.glyphOrigin.y, rule = try #require(fragment.ruleTop)
            #expect(rule > baseline + 4)
            // The next row starts below it.
            let next = try #require(bench.fragment(at: position == 2 ? 22 : 32)), below = try #require(next.textLineFragments.first)
            let letters = next.layoutFragmentFrame.minY + below.typographicBounds.minY + below.glyphOrigin.y - 11
            #expect(fragment.layoutFragmentFrame.minY + rule < letters)
        }
    }

    @Test func aNoteWithOnlyATitleOpensBelowIt() {
        let bench = Bench("# Ideias\n\n")
        bench.type("um")
        #expect(bench.text == "# Ideias\n\num")
    }

    @Test func whatIsTypedAfterAChangeFromOutsideCanBeUndone() {
        let bench = Bench("um")
        bench.moveCaret(to: 2)
        bench.type(" dois")
        bench.text = "zero\num dois"
        bench.type("!")
        #expect(bench.text == "zero\num dois!")
        bench.engine.undo()
        #expect(bench.text == "zero\num dois")
    }

    @Test func linesWithMarkersStartFromTheLeft() {
        let bench = Bench("- שלום\nשלום\n> שלום")
        #expect((bench.shown(.paragraphStyle, at: 3) as? NSParagraphStyle)?.baseWritingDirection == .leftToRight)
        #expect((bench.shown(.paragraphStyle, at: 8) as? NSParagraphStyle)?.baseWritingDirection == .natural)
        #expect((bench.shown(.paragraphStyle, at: 14) as? NSParagraphStyle)?.baseWritingDirection == .leftToRight)
    }

    @Test func escClosesOneThingAtATime() {
        let bench = Bench("texto ")
        bench.moveCaret(to: 6)
        bench.engine.openFind()
        bench.type("/")
        #expect(bench.engine.cancel() && bench.model.popup == nil && bench.model.isFinding)
        #expect(bench.engine.cancel() && !bench.model.isFinding)
        #expect(!bench.engine.cancel())
    }

    @Test func readOnlyTextDoesNotChange() {
        let bench = Bench("- [ ] a")
        bench.isEditable = false
        bench.update()
        bench.engine.perform(.bold)
        bench.controller.replaceSelection(with: "x")
        bench.view.insertNewline(nil)
        #expect(bench.text == "- [ ] a")
    }

    @Test func pastedFormattingBecomesMarkdown() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("um dois", forType: .string)
        pasteboard.setString("<p>um <b>dois</b></p>", forType: .html)
        let bench = Bench()
        bench.engine.insert(from: pasteboard)
        #expect(bench.text == "um **dois**")
    }

    @Test func pastedPicturesAreStored() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        let picture = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        pasteboard.setData(picture, forType: .png)
        let bench = Bench()
        var stored: Data?
        bench.hooks.saveImage = { stored = $0; return "Attachments/a.png" }
        bench.update()
        bench.engine.insert(from: pasteboard)
        #expect(stored == picture)
        #expect(bench.text == "![](Attachments/a.png)\n")
    }

    @Test func aPictureDraggedFromABrowserIsNotItsAddress() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/a.png", forType: .string)
        pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]), forType: .png)
        let bench = Bench()
        bench.engine.insert(from: pasteboard)
        #expect(bench.text == "https://example.com/a.png")
        bench.text = ""
        bench.hooks.saveImage = { _ in "Attachments/a.png" }
        bench.update()
        bench.engine.insert(from: pasteboard)
        #expect(bench.text == "![](Attachments/a.png)\n")
    }

    @Test func otherFormatsBecomePNGUpright() async throws {
        let context = try #require(CGContext(
            data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let tiff = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(tiff as CFMutableData, UTType.tiff.identifier as CFString, 1, nil))
        // Lying on its side, as phones store photos.
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setData(tiff as Data, forType: .tiff)
        let bench = Bench()
        var stored: Data?
        bench.hooks.saveImage = { stored = $0; return "Attachments/a.png" }
        bench.update()
        #expect(bench.engine.insert(from: pasteboard))
        for _ in 0..<5_000 where bench.text.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.text == "![](Attachments/a.png)\n")
        let png = try #require(stored)
        #expect(ImageReader.isStorable(png))
        let image = try #require(NSBitmapImageRep(data: png))
        #expect(image.pixelsWide == 4 && image.pixelsHigh == 8)
    }

    @Test func typingInALongNoteIsFast() {
        let paragraph = "Um parágrafo com **negrito**, `código` e [[Nota]].\n- [ ] tarefa\n\n"
        let bench = Bench(String(repeating: paragraph, count: 100_000 / paragraph.utf16.count + 1))
        bench.moveCaret(to: 50_000)
        bench.type("a")
        let start = ContinuousClock.now
        bench.type(String(repeating: "x", count: 50))
        let each = (ContinuousClock.now - start) / 50
        print("one key in the real text view: \(each)")
        #expect(each < .milliseconds(100))
    }
}
#endif
