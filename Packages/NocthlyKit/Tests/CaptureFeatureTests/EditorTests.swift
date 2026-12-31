import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore
import NocthlyDemo
import Testing
@testable import CaptureFeature

@Suite struct EditorCommandTests {
    @Test func everyToolHasItsOwnKey() {
        #expect(Set(EditorTool.allCases.map(\.key)).count == EditorTool.allCases.count)
        for tool in EditorTool.allCases {
            #expect(EditorCommand(KeyInput(characters: tool.key)) == .tool(tool))
            #expect(EditorCommand(KeyInput(characters: tool.key.uppercased())) == .tool(tool))
        }
    }

    @Test func noToolKeyDoesAnythingElse() {
        for key in EditorTool.allCases.map(\.key) { #expect(!["f", "[", "]"].contains(key)) }
    }

    @Test(arguments: [
        ("z", [], .undo), ("z", .shift, .redo), ("c", [], .copy), ("s", [], .save), ("s", .shift, .saveCopy), ("d", [], .duplicate),
        ("w", [], .close), ("]", [], .bringForward), ("[", [], .sendBackward), ("}", .shift, .bringToFront), ("{", .shift, .sendToBack),
        ("=", [], .zoomIn), ("+", .shift, .zoomIn), ("-", [], .zoomOut), ("0", [], .zoomToFit),
    ] as [(String, KeyInput.Modifiers, EditorCommand)])
    func withCommand(character: String, others: KeyInput.Modifiers, command: EditorCommand) {
        #expect(EditorCommand(KeyInput(characters: character, modifiers: others.union(.command))) == command)
    }

    @Test func thePanelKeepsItsOwnShortcuts() {
        for number in 1...7 { #expect(EditorCommand(KeyInput(characters: "\(number)", modifiers: .command)) == nil) }
        #expect(EditorCommand(KeyInput(characters: ",", modifiers: .command)) == nil)
        #expect(EditorCommand(KeyInput(characters: "a", modifiers: .control)) == nil)
        #expect(EditorCommand(KeyInput(characters: "a", modifiers: .option)) == nil)
    }

    @Test func coloursAndArrows() {
        #expect(EditorCommand(KeyInput(characters: "1")) == .color(0))
        #expect(EditorCommand(KeyInput(characters: "8")) == .color(7))
        #expect(EditorCommand(KeyInput(characters: "9")) == nil)
        #expect(AnnotationColor.palette.count == AnnotationColor.names.count)
        #expect(EditorCommand(KeyInput(code: 124, modifiers: .shift)) == .nudge(dx: 10, dy: 0))
        #expect(EditorCommand(KeyInput(code: 51)) == .delete)
        #expect(EditorCommand(KeyInput(code: 53)) == .escape)
    }
}

@Suite struct EditorViewportTests {
    private static let image = CGRect(x: 0, y: 0, width: 2000, height: 1000)

    private func viewport(_ width: CGFloat = 632, _ height: CGFloat = 432, visible: CGRect = image) -> EditorViewport {
        var viewport = EditorViewport(visible: visible, imageScale: 2)
        viewport.resize(to: CGSize(width: width, height: height))
        return viewport
    }

    private func isClose(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) < 0.001 && abs(a.y - b.y) < 0.001 }

    @Test func aLargeImageFitsInsideTheMargins() {
        let viewport = viewport()
        #expect(viewport.zoom == 0.3)
        #expect(viewport.percent == 60)
        #expect(viewport.frame == CGRect(x: 16, y: 66, width: 600, height: 300))
        #expect(!viewport.canPan)
    }

    @Test func aSmallImageIsNotEnlarged() {
        let viewport = viewport(visible: CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(viewport.percent == 100)
        #expect(viewport.frame.size == CGSize(width: 100, height: 50))
    }

    @Test func mappingGoesBothWays() {
        var viewport = viewport(visible: CGRect(x: 400, y: 200, width: 800, height: 600))
        viewport.zoom(by: 3, around: CGPoint(x: 100, y: 90))
        let point = CGPoint(x: 321, y: 123)
        #expect(isClose(viewport.toView(viewport.toImage(point)), point))
        #expect(isClose(viewport.toView(CGPoint(x: 400, y: 200)), viewport.frame.origin))
    }

    @Test func thePointUnderThePointerStaysStill() {
        var viewport = viewport()
        let pointer = CGPoint(x: 300, y: 220)
        viewport.zoom(by: 4, around: pointer)
        let before = viewport.toImage(pointer)
        viewport.zoom(by: 1.5, around: pointer)
        #expect(isClose(viewport.toImage(pointer), before))
        #expect(!viewport.isFitting)
        #expect(viewport.canPan)
    }

    @Test func zoomHasLimits() {
        var viewport = viewport()
        viewport.zoom(by: 10_000)
        #expect(viewport.percent == 1600)
        viewport.zoom(by: 0.000001)
        #expect(viewport.zoom == viewport.zoomRange.lowerBound)
        viewport.fit()
        #expect(viewport.isFitting)
        #expect(viewport.zoom == viewport.fittingZoom)
    }

    @Test func theImageCannotBePushedAway() {
        var viewport = viewport()
        viewport.pan(by: CGSize(width: 500, height: 500))
        #expect(viewport.frame.origin == CGPoint(x: 16, y: 66), "what fits stays centred")
        viewport.zoom(to: 1, around: CGPoint(x: 316, y: 216))
        viewport.pan(by: CGSize(width: 9999, height: 9999))
        #expect(viewport.frame.origin == CGPoint(x: 16, y: 16))
        viewport.pan(by: CGSize(width: -9999, height: -9999))
        #expect(viewport.frame.maxX == 616)
        #expect(viewport.frame.maxY == 416)
    }

    @Test func resizingKeepsTheCentreWhenZoomed() {
        var viewport = viewport()
        viewport.zoom(to: 1, around: CGPoint(x: 316, y: 216))
        let center = viewport.toImage(CGPoint(x: 316, y: 216))
        viewport.resize(to: CGSize(width: 800, height: 500))
        #expect(isClose(viewport.toImage(CGPoint(x: 400, y: 250)), center))
        viewport.fit()
        viewport.resize(to: CGSize(width: 1000, height: 600))
        #expect(viewport.zoom == viewport.fittingZoom)
    }

    @Test func theWindowIsNeverTooSmallNorTooLarge() {
        #expect(EditorMetrics.windowSize(forImage: CGSize(width: 10, height: 10)) == CGSize(width: 860, height: 560))
        #expect(EditorMetrics.windowSize(forImage: CGSize(width: 5000, height: 5000)) == CGSize(width: 1240, height: 860))
    }
}

@MainActor
@Suite struct AnnotationEditorModelTests {
    @MainActor
    private final class Bench {
        let folder = TemporaryFolder()
        let capture: FakeCapture
        let captures = DemoCaptures()
        let notes = DemoNotes([])
        let system = FakeSystem()
        let drafts = CaptureDrafts()
        let settings = SettingsStore(fileURL: nil)
        let notch = NotchModel()
        let item: CaptureItem
        let services: AppServices
        let model: AnnotationEditorModel
        var closes = 0

        init(width: Int = 400, height: Int = 300) throws {
            capture = FakeCapture(folder: folder.url)
            item = try folder.screenshot(width: width, height: height, text: "old words")
            captures.save(item)
            var services = AppServices.demo()
            services.capture = capture
            services.captures = captures
            services.notes = notes
            services.system = system
            self.services = services
            model = AnnotationEditorModel(
                item: item, image: TestImage.captured(width, height, scale: 1), services: services, settings: settings, notch: notch, drafts: drafts,
                copier: CaptureCopier(system: system, clipboard: system.makeClipboard())
            )
            model.onClose = { [weak self] in self?.closes += 1 }
            model.resize(to: CGSize(width: 432, height: 332))
        }

        func reopened() -> AnnotationEditorModel {
            AnnotationEditorModel(
                item: item, image: TestImage.captured(400, 300, scale: 1), services: services, settings: settings, notch: notch, drafts: drafts
            )
        }

        @discardableResult
        func draw(_ tool: EditorTool, _ start: CGPoint = CGPoint(x: 50, y: 50), _ end: CGPoint = CGPoint(x: 150, y: 120)) -> Annotation? {
            model.choose(tool)
            _ = model.pointerDown(at: start)
            model.pointerDragged(to: end)
            model.pointerUp()
            return model.document.annotations.last
        }

        var stamp: Date? { CaptureStore.modificationDate(of: item.fileURL) }
    }

    // MARK: Drawing

    @Test(arguments: EditorTool.allCases.filter { $0.kind != nil })
    func eachToolDrawsItsKind(tool: EditorTool) throws {
        let bench = try Bench()
        #expect(!bench.model.isDirty)
        let annotation = try #require(bench.draw(tool))
        #expect(annotation.kind == tool.kind)
        #expect(bench.model.isDirty)
        #expect((bench.model.document.selectedID != nil) == tool.leavesSelected)
        #expect(bench.model.tool == tool, "ready for the next one")
        bench.model.undo()
        #expect(bench.model.document.annotations.isEmpty)
        #expect(!bench.model.isDirty)
        bench.model.redo()
        #expect(bench.model.document.annotations.count == 1)
    }

    @Test func stepsCountUp() throws {
        let bench = try Bench()
        bench.draw(.step, CGPoint(x: 50, y: 50), CGPoint(x: 50, y: 50))
        #expect(bench.model.stepNumber == 1)
        bench.draw(.step, CGPoint(x: 200, y: 50), CGPoint(x: 200, y: 50))
        #expect(bench.model.stepNumber == 2)
        #expect(bench.model.stepCount == 2)
        bench.model.setStepNumber(1)
        #expect(bench.model.stepNumber == 1)
        #expect(bench.model.document.annotations.count == 2)
    }

    @Test func selectingMovingAndArranging() throws {
        let bench = try Bench()
        let first = try #require(bench.draw(.blur))
        let second = try #require(bench.draw(.pixelate, CGPoint(x: 200, y: 200), CGPoint(x: 260, y: 260)))
        bench.model.choose(.select)
        #expect(bench.model.pointerDown(at: CGPoint(x: 100, y: 80)))
        bench.model.pointerDragged(to: CGPoint(x: 110, y: 95))
        bench.model.pointerUp()
        #expect(bench.model.document.selectedID == first.id)
        #expect(bench.model.document[first.id]?.bounds == first.bounds.offsetBy(dx: 10, dy: 15))
        #expect(bench.model.perform(.bringToFront))
        #expect(bench.model.document.annotations.map(\.id) == [second.id, first.id])
        #expect(bench.model.perform(.nudge(dx: -10, dy: 0)))
        #expect(bench.model.document[first.id]?.bounds == first.bounds.offsetBy(dx: 0, dy: 15))
        #expect(bench.model.perform(.duplicate))
        #expect(bench.model.document.annotations.count == 3)
        #expect(bench.model.perform(.delete))
        #expect(bench.model.document.annotations.count == 2)
        #expect(!bench.model.pointerDown(at: CGPoint(x: 390, y: 10)), "an empty place moves the image")
    }

    @Test func styleSticksToTheNextMark() throws {
        let bench = try Bench()
        let first = try #require(bench.draw(.rectangle))
        #expect(bench.model.perform(.color(4)))
        #expect(bench.model.perform(.thicker))
        #expect(bench.model.perform(.toggleFill))
        #expect(bench.model.document[first.id]?.style.color == AnnotationColor.palette[4])
        let second = try #require(bench.draw(.ellipse, CGPoint(x: 200, y: 200), CGPoint(x: 280, y: 280)))
        #expect(second.style.color == AnnotationColor.palette[4])
        #expect(second.style.isFilled)
        #expect(bench.model.weight == .thick)
        let marker = try #require(bench.draw(.highlighter, CGPoint(x: 10, y: 280), CGPoint(x: 100, y: 280)))
        #expect(marker.style.color == .yellow, "the highlighter keeps its own colour")
    }

    // MARK: Text

    @Test func textIsTypedInPlace() throws {
        let bench = try Bench()
        bench.model.choose(.text)
        #expect(bench.model.pointerDown(at: CGPoint(x: 100, y: 100)))
        #expect(bench.model.typing != nil)
        #expect(!bench.model.isDirty)
        bench.model.type("Olá")
        #expect(bench.model.isDirty)
        #expect(bench.model.pointerDown(at: CGPoint(x: 300, y: 250)), "a click elsewhere only finishes")
        #expect(bench.model.typing == nil)
        let text = try #require(bench.model.document.annotations.first)
        guard case .text("Olá", let box) = text.shape else {
            Issue.record("expected the text")
            return
        }
        #expect(box.width > 0)

        #expect(bench.model.perform(.confirm), "Return edits the selected text")
        #expect(bench.model.typing?.text == "Olá")
        bench.model.type("Olá, tudo bem")
        #expect(bench.model.perform(.escape))
        #expect(bench.model.document.annotations.count == 1)
        bench.model.undo()
        guard case .text("Olá", _)? = bench.model.document.annotations.first?.shape else {
            Issue.record("one undo takes back one edit")
            return
        }
    }

    @Test func emptyTextLeavesNothing() throws {
        let bench = try Bench()
        bench.model.choose(.text)
        _ = bench.model.pointerDown(at: CGPoint(x: 100, y: 100))
        bench.model.type("   ")
        bench.model.choose(.arrow)
        #expect(bench.model.document.annotations.isEmpty)
        #expect(!bench.model.isDirty)
    }

    @Test func undoInTheMiddleOfADragPutsTheMarkBack() throws {
        let bench = try Bench()
        let mark = try #require(bench.draw(.rectangle))
        bench.model.choose(.select)
        _ = bench.model.pointerDown(at: CGPoint(x: 50, y: 80))
        bench.model.pointerDragged(to: CGPoint(x: 70, y: 80))
        bench.model.undo()
        #expect(bench.model.document[mark.id]?.bounds == mark.bounds)
        // The button is still down.
        bench.model.pointerDragged(to: CGPoint(x: 90, y: 80))
        bench.model.pointerDragged(to: CGPoint(x: 110, y: 80))
        bench.model.pointerUp()
        #expect(bench.model.document[mark.id]?.bounds == mark.bounds)
        bench.model.undo()
        #expect(bench.model.document.annotations.isEmpty, "the drag left no steps behind")
    }

    // MARK: Crop

    @Test func undoWhileCroppingLeavesTheCropAsItWas() throws {
        let bench = try Bench()
        bench.draw(.arrow)
        bench.model.choose(.crop)
        _ = bench.model.pointerDown(at: CGPoint(x: 100, y: 60))
        bench.model.pointerDragged(to: CGPoint(x: 300, y: 210))
        bench.model.pointerUp()
        bench.model.undo()
        #expect(bench.model.cropDraft == nil)
        #expect(bench.model.document.crop == nil)
        #expect(bench.model.document.annotations.count == 1)
    }

    @Test func cropping() throws {
        let bench = try Bench()
        bench.model.choose(.crop)
        #expect(bench.model.cropDraft == CGRect(x: 0, y: 0, width: 400, height: 300))
        _ = bench.model.pointerDown(at: CGPoint(x: 100, y: 60))
        bench.model.pointerDragged(to: CGPoint(x: 300, y: 210))
        bench.model.pointerUp()
        #expect(bench.model.cropDraft == CGRect(x: 100, y: 60, width: 200, height: 150))
        #expect(bench.model.perform(.nudge(dx: 10, dy: 0)))
        #expect(bench.model.perform(.confirm))
        #expect(bench.model.document.crop == CGRect(x: 110, y: 60, width: 200, height: 150))
        #expect(bench.model.viewport.visible == CGRect(x: 110, y: 60, width: 200, height: 150))
        #expect(bench.model.tool == .arrow, "back to the tool from before")

        bench.model.choose(.crop)
        #expect(bench.model.viewport.visible == CGRect(x: 0, y: 0, width: 400, height: 300), "everything can be seen again")
        #expect(bench.model.perform(.escape))
        #expect(bench.model.document.crop == CGRect(x: 110, y: 60, width: 200, height: 150))
        bench.model.undo()
        #expect(bench.model.document.crop == nil)
        #expect(!bench.model.isDirty)
    }

    // MARK: Saving

    @Test func theOriginalIsKeptUntilSaved() async throws {
        let bench = try Bench()
        let before = try Data(contentsOf: bench.item.fileURL)
        bench.draw(.pixelate)
        await bench.model.copy()
        #expect(bench.system.images.count == 1)
        #expect(try Data(contentsOf: bench.item.fileURL) == before)
        #expect(bench.model.isDirty)

        await bench.model.save()
        #expect(!bench.model.isDirty)
        #expect(!bench.model.differsFromFile)
        #expect(bench.captures.captures(limit: 1).first?.recognizedText == "", "what a blur hid must not be found by a search")
        #expect(bench.model.document.annotations.count == 1, "it can still be changed")
        bench.model.undo()
        #expect(bench.model.isDirty)
    }

    @Test func theWordsAreReadAgainAfterSaving() async throws {
        let bench = try Bench()
        bench.capture.state.withLock { $0.text = "new words" }
        bench.draw(.rectangle)
        await bench.model.save()
        #expect(await eventually { bench.captures.captures(limit: 1).first?.recognizedText == "new words" })
    }

    @Test func whatIsDrawnWhileSavingIsNotTakenForSaved() async throws {
        let bench = try Bench()
        bench.draw(.rectangle)
        let saving = Task { await bench.model.save() }
        while bench.model.work == nil { await Task.yield() }
        bench.draw(.blur, CGPoint(x: 200, y: 200), CGPoint(x: 260, y: 260))
        await saving.value
        #expect(bench.model.toast != nil)
        #expect(bench.model.isDirty, "the file does not have the blur")
        await bench.model.save()
        #expect(!bench.model.isDirty)
    }

    @Test func wordsAreForgottenWhenTheSavedImageHasNone() async throws {
        let bench = try Bench()
        bench.draw(.blur)
        // Reading the original ends after the save.
        await bench.model.save()
        var stale = bench.model.item
        stale.recognizedText = "secret"
        bench.captures.save(stale)
        #expect(await eventually { bench.captures.captures(limit: 1).first?.recognizedText == "" })
    }

    @Test func savingTheCropChangesTheSize() async throws {
        let bench = try Bench()
        bench.model.choose(.crop)
        _ = bench.model.pointerDown(at: CGPoint(x: 100, y: 60))
        bench.model.pointerDragged(to: CGPoint(x: 300, y: 210))
        bench.model.pointerUp()
        await bench.model.save()
        #expect(bench.model.cropDraft == nil)
        #expect(bench.model.item.pixelWidth == 200)
        #expect(bench.captures.captures(limit: 1).first?.pixelHeight == 150)
    }

    @Test func aCopyLeavesTheFileAlone() async throws {
        let bench = try Bench()
        let before = try Data(contentsOf: bench.item.fileURL)
        bench.draw(.rectangle)
        await bench.model.saveCopy()
        #expect(try Data(contentsOf: bench.item.fileURL) == before)
        #expect(bench.captures.captures(limit: 9).count == 2)
        #expect(!bench.model.isDirty, "the work is safe")
        #expect(bench.model.differsFromFile, "but it can still go into this file")
        bench.model.requestClose()
        #expect(bench.closes == 1)
    }

    @Test func aFailedSaveKeepsTheWork() async throws {
        let bench = try Bench()
        bench.draw(.rectangle)
        try FileManager.default.removeItem(at: bench.folder.url)
        await bench.model.save()
        #expect(bench.model.isDirty)
        #expect(bench.model.toast != nil)
        #expect(bench.model.work == nil)
    }

    // MARK: Closing

    @Test func closingAsksOnlyWhenThereIsSomethingToLose() throws {
        let bench = try Bench()
        bench.model.requestClose()
        #expect(bench.closes == 1)
        bench.draw(.arrow)
        bench.model.requestClose()
        #expect(bench.closes == 1)
        #expect(bench.model.isConfirmingClose)
        #expect(!bench.model.perform(.delete), "the question has the keyboard")
        bench.model.isConfirmingClose = false
        bench.model.discardAndClose()
        #expect(bench.closes == 2)
        bench.model.keepDraft()
        #expect(!bench.drafts.contains(bench.item.id))
    }

    @Test func escapeGoesBackOneStepAtATime() throws {
        let bench = try Bench()
        #expect(!bench.model.perform(.escape), "nothing to do: the panel can use it")
        bench.draw(.arrow)
        bench.model.preview = .found
        #expect(bench.model.perform(.escape))
        #expect(bench.model.preview == nil)
        #expect(bench.model.document.selectedID != nil)
        #expect(bench.model.perform(.escape))
        #expect(bench.model.document.selectedID == nil)
        #expect(!bench.model.isConfirmingClose)
        #expect(bench.model.perform(.escape))
        #expect(bench.model.isConfirmingClose)
    }

    @Test func escapeTakesBackAStrokeInTheMiddle() throws {
        let bench = try Bench()
        bench.model.choose(.rectangle)
        _ = bench.model.pointerDown(at: CGPoint(x: 10, y: 10))
        bench.model.pointerDragged(to: CGPoint(x: 90, y: 90))
        #expect(bench.model.perform(.escape))
        #expect(bench.model.document.annotations.isEmpty)
        bench.model.pointerUp()
        #expect(!bench.model.isDirty)
    }

    @Test func aDraftComesBackWithItsHistory() async throws {
        let bench = try Bench()
        bench.draw(.arrow)
        bench.model.keepDraft()
        #expect(bench.drafts.contains(bench.item.id))
        let reopened = bench.reopened()
        #expect(reopened.document.annotations.count == 1)
        #expect(reopened.isDirty)
        reopened.undo()
        #expect(!reopened.isDirty)
        reopened.redo()
        await reopened.save()
        #expect(!bench.drafts.contains(bench.item.id))
    }

    @Test func draftsAreBounded() {
        let drafts = CaptureDrafts(limit: 2)
        let ids = (0..<3).map { _ in UUID() }
        for id in ids { drafts.keep(.init(document: AnnotationDocument(baseSize: .zero), onDisk: EditorContent()), for: id) }
        #expect(!drafts.contains(ids[0]))
        #expect(drafts.contains(ids[1]) && drafts.contains(ids[2]))
    }

    // MARK: Other places

    @Test func theAssistantGetsTheFinishedImage() async throws {
        let bench = try Bench()
        bench.draw(.blur)
        await bench.model.askAssistant()
        #expect(bench.notch.state.route == .assistant(conversation: nil))
        #expect(bench.drafts.contains(bench.item.id), "leaving the editor loses nothing")
    }

    @Test func theImageGoesIntoANote() async throws {
        let bench = try Bench()
        let note = Note(body: "# Projeto\n\nTexto.\n")
        bench.notes.save(note)
        await bench.model.attach(toNote: note.id)
        let changed = try #require(bench.notes.note(id: note.id))
        #expect(changed.body.hasPrefix("# Projeto\n\nTexto.\n\n!["))
        await bench.model.attach(toNote: nil)
        #expect(bench.notes.notes().count == 2)
    }

    @Test func theTextCanBeCheckedBeforeItIsCopied() async throws {
        let bench = try Bench()
        bench.capture.state.withLock { $0.text = " Fatura 2041\n" }
        await bench.model.readText()
        #expect(bench.model.preview == .found)
        #expect(bench.model.foundText == "Fatura 2041")
        bench.model.foundText = "Fatura 2042"
        bench.model.copyFoundText()
        #expect(bench.system.texts == ["Fatura 2042"])
        #expect(bench.model.preview == nil)
    }

    @Test func draggingGivesTheFileOrAFinishedCopy() async throws {
        let bench = try Bench()
        #expect(await bench.model.fileToDrag() == bench.item.fileURL)
        bench.draw(.arrow)
        let copy = try #require(await bench.model.fileToDrag())
        #expect(copy != bench.item.fileURL)
        #expect(copy.deletingPathExtension().lastPathComponent == bench.item.fileURL.deletingPathExtension().lastPathComponent)
        #expect(CaptureStore.exists(copy))
        try FileManager.default.removeItem(at: copy.deletingLastPathComponent())
    }

    @Test func draggingTakesWhatIsOnScreen() async throws {
        let bench = try Bench()
        bench.model.choose(.text)
        _ = bench.model.pointerDown(at: CGPoint(x: 100, y: 100))
        bench.model.type("Olá")
        let typed = try #require(await bench.model.fileToDrag())
        #expect(typed != bench.item.fileURL)
        #expect(bench.model.typing != nil, "the pointer over the button does not end the typing")
        #expect(bench.model.document.annotations.isEmpty)
        bench.model.finishTyping()

        let first = try #require(await bench.model.fileToDrag())
        #expect(await bench.model.fileToDrag() == first, "nothing changed, so it is ready at once")
        bench.model.undo()
        #expect(await bench.model.fileToDrag() == bench.item.fileURL)
        bench.draw(.blur)
        #expect(await bench.model.fileToDrag() != first)
    }

    @Test func aMissingFileIsExplained() async throws {
        let bench = try Bench()
        try FileManager.default.removeItem(at: bench.item.fileURL)
        let model = AnnotationEditorModel(item: bench.item, services: bench.services, settings: bench.settings, notch: bench.notch, drafts: bench.drafts)
        await model.load()
        #expect(model.phase == .failed(CaptureText.message(for: CaptureFileError.missing)))
        #expect(!model.perform(.tool(.arrow)))
        #expect(!model.isDirty)
    }

    @Test func largeImagesAreReducedForTheAssistant() {
        #expect(EditorOutput.reducedSize(CGSize(width: 5120, height: 2880), to: 2048) == CGSize(width: 2048, height: 1152))
        #expect(EditorOutput.reducedSize(CGSize(width: 300, height: 200), to: 2048) == CGSize(width: 300, height: 200))
    }

    @Test func onlyWhatChangedIsRedrawn() throws {
        let bench = try Bench()
        let empty = bench.model.document
        bench.draw(.blur, CGPoint(x: 50, y: 50), CGPoint(x: 90, y: 90))
        let area = try #require(AnnotationCanvasView.difference(empty, bench.model.document))
        #expect(area.contains(CGRect(x: 50, y: 50, width: 40, height: 40)))
        #expect(area.width < 120)
        #expect(AnnotationCanvasView.difference(bench.model.document, bench.model.document) == nil)
    }
}
