#if os(macOS)
import AppKit
import NocthlyCore
import Testing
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
            text: text, controller: controller, fontSize: 15, isEditable: isEditable, label: "Nota", hooks: hooks
        ) { [weak self] in self?.text = $0 }
    }

    func type(_ text: String) {
        for character in text {
            if character == "\n" { view.insertNewline(nil) } else { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    func moveCaret(to position: Int) { view.setSelectedRange(NSRange(location: position, length: 0)) }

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
        #expect(shown.pointSize == 24)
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
        #expect((bench.shown(.font, at: 3) as? NSFont)?.pointSize == 24)
        bench.view.deleteBackward(nil)
        #expect((bench.shown(.font, at: 0) as? NSFont)?.pointSize == 15)
    }

    @Test func aFenceRestylesTheLinesBelow() {
        let bench = Bench("a\n# b")
        #expect((bench.shown(.font, at: 4) as? NSFont)?.pointSize == 24)
        bench.moveCaret(to: 0)
        bench.engine.replaceSelection(with: "```\n")
        #expect((bench.shown(.font, at: 8) as? NSFont)?.pointSize == 13)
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

    /// Temporary: finds out why undo does nothing after an edit rule.
    @Test func undoProbe() {
        func state(_ bench: Bench, _ name: String) {
            let manager = bench.view.undoManager
            print("undo \(name): view=\(bench.view.string.debugDescription) text=\(bench.text.debugDescription) "
                + "canUndo=\(manager?.canUndo ?? false) canRedo=\(manager?.canRedo ?? false) level=\(manager?.groupingLevel ?? -1) "
                + "registers=\(manager?.isUndoRegistrationEnabled ?? false) selection=\(bench.view.selectedRange())")
        }
        let typed = Bench("um")
        typed.moveCaret(to: 2)
        typed.type("x")
        state(typed, "typed")
        typed.engine.undo()
        state(typed, "typed, undone")

        let ruled = Bench("um dois")
        ruled.view.setSelectedRange(NSRange(location: 3, length: 4))
        ruled.engine.perform(.bold)
        state(ruled, "bold")
        ruled.view.undoManager?.undo()
        state(ruled, "bold, undone once")
        if ruled.view.undoManager?.canUndo == true { ruled.view.undoManager?.undo() }
        state(ruled, "bold, undone twice")

        for (name, usesContent, breaks) in [("storage", false, false), ("content", true, false), ("content and break", true, true)] {
            let bare = Bench("um dois")
            guard let storage = bare.view.textStorage, let content = bare.view.textContentStorage else { continue }
            if breaks { bare.view.breakUndoCoalescing() }
            let range = NSRange(location: 3, length: 4)
            print("undo \(name) may change: \(bare.view.shouldChangeText(in: range, replacementString: "tres"))")
            if usesContent {
                content.performEditingTransaction { storage.replaceCharacters(in: range, with: "tres") }
            } else {
                storage.replaceCharacters(in: range, with: "tres")
            }
            bare.view.didChangeText()
            if breaks { bare.view.breakUndoCoalescing() }
            state(bare, name)
            if bare.view.undoManager?.canUndo == true { bare.view.undoManager?.undo() }
            state(bare, "\(name), undone")
        }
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
        bench.type("/")
        #expect(bench.model.popup?.items.count == SlashEntry.builtIn.count)
        bench.type("h2")
        #expect(bench.model.popup?.items.count == 1)
        bench.view.insertNewline(nil)
        #expect(bench.text == "## " && bench.model.popup == nil)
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
