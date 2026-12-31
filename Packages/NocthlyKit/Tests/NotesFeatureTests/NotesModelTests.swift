import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyEditor
@testable import NotesFeature
import Testing

@MainActor
@Suite struct NotesModelTests {
    // MARK: List

    @Test func pinnedComeFirstThenTheLastEdited() async {
        let screen = Screen([
            note("velha", age: 300), note("nova", age: 1),
            note("fixada velha", age: 900, pinned: true), note("fixada", age: 400, pinned: true),
        ])
        await screen.load()
        #expect(screen.titles == ["fixada", "fixada velha", "nova", "velha"])
        screen.close()
    }

    @Test func theListOpensWithTheLastEditedNoteBesideIt() async {
        let screen = Screen([note("fixada", age: 400, pinned: true), note("recente", age: 5)])
        await screen.load()
        #expect(screen.model.document?.text == "recente")
        #expect(screen.model.focusRequest.target == .list)
        screen.close()
    }

    @Test func theListOpensWithTheNoteLeftOpen() async {
        let first = note("a", age: 5), second = note("b", age: 50)
        let screen = Screen([first, second])
        await screen.load()
        screen.model.select(second.id)
        await screen.reopen()
        #expect(screen.model.document?.id == second.id)
        screen.close()
    }

    @Test func anEditMovesTheNoteUp() async {
        let old = note("velha", age: 300)
        let screen = Screen([note("nova", age: 1), old])
        await screen.load()
        screen.model.select(old.id)
        screen.model.document?.edit("velha editada")
        await eventually { screen.titles == ["velha editada", "nova"] }
        screen.close()
    }

    @Test func aFailedReadingCanBeTriedAgain() async {
        let screen = Screen()
        var services = screen.services
        services.notes = NotesSamples.Repository(.unreadable)
        let model = NotesModel(services: services, notch: screen.notch)
        await model.load()
        guard case .failed(let message) = model.phase else { Issue.record("Expected a failure"); return }
        #expect(message == L("O arquivo de dados está em uso por outro programa.", "The data file is in use by another program."))
    }

    @Test func thePinIsKeptAndDoesNotChangeTheDate() async {
        let old = note("velha", age: 300), screen = Screen([note("nova", age: 1), old])
        await screen.load()
        screen.model.togglePin(old.id)
        #expect(screen.titles == ["velha", "nova"])
        await eventually { screen.repository.stored(old.id)?.isPinned == true }
        #expect(screen.repository.stored(old.id)?.updatedAt == old.updatedAt)
        screen.model.togglePin(old.id)
        await eventually { screen.repository.stored(old.id)?.isPinned == false }
        #expect(screen.titles == ["nova", "velha"])
        screen.close()
    }

    // MARK: Keyboard

    @Test func arrowsMoveAndStopAtTheEnds() async {
        let screen = Screen([note("a", age: 1), note("b", age: 2), note("c", age: 3)])
        await screen.load()
        screen.model.move(by: 1)
        #expect(screen.model.document?.text == "b")
        screen.model.move(by: 1)
        screen.model.move(by: 1)
        #expect(screen.model.document?.text == "c")
        for _ in 0..<5 { screen.model.move(by: -1) }
        #expect(screen.model.document?.text == "a")
        screen.close()
    }

    @Test func aHeldArrowOnlyOpensWhereItStops() async {
        let screen = Screen([note("a", age: 1), note("b", age: 2), note("c", age: 3)])
        await screen.load()
        let first = screen.model.document
        screen.model.move(by: 1, isHeld: true)
        screen.model.move(by: 1, isHeld: true)
        #expect(screen.model.document === first)
        #expect(screen.model.selectedID != first?.id)
        await eventually { screen.model.document?.text == "c" }
        screen.close()
    }

    @Test func returnGoesToTheText() async {
        let screen = Screen([note("a")])
        await screen.load()
        screen.model.enter()
        #expect(screen.model.focusRequest.target == .editor)
        screen.close()
    }

    // MARK: Route

    @Test func theRouteDecidesWhatIsShown() async {
        let first = note("a", age: 1), second = note("b", age: 2)
        let screen = Screen([first, second], route: second.id)
        await screen.load()
        #expect(!screen.model.isListVisible)
        #expect(screen.model.document?.id == second.id)
        #expect(screen.model.focusRequest.target == .editor)

        // Esc.
        screen.notch.send(.escape)
        screen.model.follow(screen.notch.state.route)
        #expect(screen.model.isListVisible)
        #expect(screen.model.document?.id == second.id)

        screen.model.toggleList()
        #expect(screen.notch.state.route == .notes(note: second.id))
        screen.close()
    }

    @Test func anUnknownNoteIsANewOne() async {
        let id = UUID(), screen = Screen([note("a")], route: id)
        await screen.load()
        #expect(screen.model.document?.id == id)
        #expect(screen.model.document?.isBlank == true)
        #expect(screen.model.focusRequest.target == .editor)
        #expect(screen.repository.log.isEmpty)
        screen.model.document?.edit("ideia rápida")
        screen.close()
        await eventually { screen.repository.stored(id)?.body == "ideia rápida" }
    }

    @Test func theQuickNoteOpensANewNoteEachTime() {
        let notch = NotchModel()
        NotesActions.openQuickNote(in: notch)
        let first = notch.state.route
        NotesActions.openQuickNote(in: notch)
        guard case .notes(.some) = first else { Issue.record("Expected a note"); return }
        #expect(notch.state.isExpanded)
        #expect(notch.state.route != first)
    }

    // MARK: Saving

    @Test func switchingSavesWhatWasBeingWritten() async {
        let first = note("a", age: 1), second = note("b", age: 2), screen = Screen([first, second])
        await screen.load()
        screen.model.document?.edit("a mudou")
        screen.model.select(second.id)
        screen.model.document?.edit("b mudou")
        screen.model.select(first.id)
        #expect(screen.model.document?.text == "a mudou")
        await screen.model.session.saver.finish()
        #expect(screen.repository.log == ["save a mudou", "save b mudou"])
        screen.close()
    }

    @Test func closingSavesWhatWasBeingWritten() async {
        let first = note("a"), screen = Screen([first])
        await screen.load()
        screen.model.document?.edit("até o fim")
        screen.close()
        await eventually { screen.repository.stored(first.id)?.body == "até o fim" }
    }

    @Test func quittingWaitsForTheText() async {
        let first = note("a"), screen = Screen([first])
        await screen.load()
        screen.model.document?.edit("antes de sair")
        await NotesActions.finishSaving()
        #expect(screen.repository.stored(first.id)?.body == "antes de sair")
        screen.close()
    }

    @Test func textThatCouldNotBeSavedIsThereNextTime() async {
        let first = note("a", age: 1), screen = Screen([first, note("b", age: 2)])
        await screen.load()
        screen.repository.state.withLock { $0.failsToWrite = true }
        screen.model.document?.edit("só na memória")
        await screen.reopen()
        #expect(screen.model.document?.text == "só na memória")
        screen.repository.state.withLock { $0.failsToWrite = false }
        screen.model.document?.retrySaving()
        await eventually { screen.repository.stored(first.id)?.body == "só na memória" }
        screen.close()
    }

    @Test func aNewNoteLeftEmptyDisappears() async {
        let first = note("a"), screen = Screen([first])
        await screen.load()
        screen.model.create()
        #expect(screen.titles == ["", "a"])
        screen.model.document?.edit("x")
        await eventually { screen.titles == ["x", "a"] && screen.repository.log == ["save x"] }
        screen.model.document?.edit("")
        screen.model.select(first.id)
        await screen.model.session.saver.finish()
        #expect(screen.titles == ["a"])
        #expect(screen.repository.log.last?.hasPrefix("delete") == true)
        screen.close()
    }

    // MARK: Changes from outside

    @Test func followsChangesFromOutside() async {
        let first = note("a", age: 1), added = note("de fora", age: 0.5), screen = Screen([first])
        await screen.load()
        screen.repository.changeOutside { notes in
            notes[first.id]?.body = "a de fora"
            notes[added.id] = added
        }
        await eventually { screen.model.document?.text == "a de fora" && screen.titles == ["de fora", "a de fora"] }
        screen.close()
    }

    @Test func anOutsideChangeWhileWritingIsKeptInACopy() async {
        let first = note("v1"), screen = Screen([first])
        await screen.load()
        screen.model.document?.edit("v1 e o que escrevi")
        screen.repository.changeOutside { $0[first.id]?.body = "v1 de outro app" }
        let copy = "v1 de outro app " + L("(conflito)", "(conflict)")
        await eventually { Set(screen.titles) == ["v1 e o que escrevi", copy] }
        #expect(screen.repository.log == ["save \(copy)", "save v1 e o que escrevi"])
        #expect(screen.model.document?.text == "v1 e o que escrevi")
        #expect(screen.model.toast != nil)
        // What was just written is the version known from now on.
        screen.model.document?.edit("v2")
        await eventually { screen.repository.stored(first.id)?.body == "v2" }
        #expect(screen.repository.state.withLock { $0.notes.count } == 2)
        screen.close()
    }

    @Test func aFailedSaveTriedAgainIsNotAConflict() async {
        let first = note("v1"), screen = Screen([first])
        await screen.load()
        screen.repository.state.withLock { $0.failsToWrite = true }
        for text in ["v2", "v3"] {
            screen.model.document?.edit(text)
            screen.model.saveNow()
            await screen.model.session.saver.finish()
        }
        await screen.reopen()
        screen.repository.state.withLock { $0.failsToWrite = false }
        screen.model.document?.retrySaving()
        await screen.model.session.saver.finish()
        #expect(screen.repository.log == ["save v3"])
        screen.close()
    }

    /// Quitting saves what is on screen and tries again what failed. The failed version is older.
    @Test func theLastWordsWinOverAFailedVersion() async {
        let first = note("v1"), screen = Screen([first])
        await screen.load()
        screen.repository.state.withLock { $0.failsToWrite = true }
        screen.model.document?.edit("v2")
        screen.model.saveNow()
        await screen.model.session.saver.finish()
        screen.repository.state.withLock { $0.failsToWrite = false }
        screen.model.document?.edit("v3")
        await NotesActions.finishSaving()
        #expect(screen.repository.stored(first.id)?.body == "v3")
        #expect(screen.model.session.saver.failures.isEmpty)
        screen.close()
    }

    @Test func anOldReadingNeverUndoesWhatWasWritten() async {
        let first = note("v1"), gate = Gate(), screen = Screen([first])
        await screen.load()
        // A reading starts with the old text and only ends after a new one was typed and saved.
        screen.repository.state.withLock { $0.readGate = gate }
        let reading = Task { await screen.model.reload() }
        for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(1)) }
        screen.model.document?.edit("v2")
        screen.model.document?.saveNow()
        await screen.model.session.saver.finish()
        await gate.open()
        await reading.value
        #expect(screen.model.document?.text == "v2")
        #expect(screen.titles == ["v2"])
        screen.close()
    }

    @Test func aNoteDeletedOutsideGivesPlaceToAnother() async {
        let first = note("a", age: 1), screen = Screen([first, note("b", age: 2)])
        await screen.load()
        screen.repository.changeOutside { $0[first.id] = nil }
        await eventually { screen.model.document?.text == "b" }
        #expect(screen.model.toast != nil)
        screen.close()
    }

    // MARK: Delete

    @Test func deletingOpensTheNextAndUndoBringsEverythingBack() async {
        let first = note("a", age: 1), second = note("b", age: 2, meeting: UUID()), third = note("c", age: 3)
        let screen = Screen([first, second, third])
        await screen.load()
        screen.model.select(second.id)
        screen.model.document?.edit("b com texto novo")
        screen.model.delete(second.id)
        #expect(screen.titles == ["a", "c"])
        #expect(screen.model.document?.id == third.id)
        #expect(screen.model.toast != nil)
        await eventually { screen.repository.stored(second.id) == nil }

        var expected = second
        expected.body = "b com texto novo"
        screen.model.restore(expected, reopens: true)
        #expect(screen.titles == ["a", "b com texto novo", "c"])
        #expect(screen.model.document?.text == "b com texto novo")
        await eventually { screen.repository.stored(second.id) == expected }
        screen.close()
    }

    @Test func deletingAloneGoesBackToTheList() async {
        let first = note("a", age: 1), screen = Screen([first, note("b", age: 2)], route: first.id)
        await screen.load()
        screen.model.delete(first.id)
        #expect(screen.notch.state.route == .notes(note: nil))
        #expect(screen.model.document?.text == "b")
        screen.close()
    }

    @Test func deletingTheLastNoteLeavesNothingOpen() async {
        let only = note("a"), screen = Screen([only])
        await screen.load()
        screen.model.delete(only.id)
        #expect(screen.model.document == nil)
        #expect(screen.model.items.isEmpty)
        screen.close()
    }

    @Test func anEmptyDraftIsDeletedWithoutAsking() async {
        let screen = Screen([note("a")])
        await screen.load()
        screen.model.create()
        if let id = screen.model.document?.id { screen.model.delete(id) }
        #expect(screen.model.toast == nil)
        #expect(screen.titles == ["a"])
        screen.close()
    }

    @Test func aDeletionThatFailsBringsTheNoteBack() async {
        let first = note("a"), screen = Screen([first])
        await screen.load()
        screen.repository.state.withLock { $0.failsToWrite = true }
        screen.model.delete(first.id)
        await eventually { screen.titles == ["a"] }
        screen.close()
    }

    // MARK: Search

    @Test func searchesOnceAfterThePersonStops() async {
        let screen = Screen([note("# Plano\nlançar o beta", age: 1), note("# Compras\npão", age: 2)])
        await screen.load()
        for text in ["b", "be", "beta"] { screen.model.query = text }
        await eventually { screen.model.hits != nil }
        #expect(screen.repository.state.withLock { $0.searches } == ["beta"])
        #expect(screen.titles == ["Plano"])
        #expect(screen.model.visibleItems.first?.excerpt == "lançar o beta")
        screen.model.query = ""
        #expect(screen.titles == ["Plano", "Compras"])
        screen.close()
    }

    @Test func returnOpensTheFirstResult() async {
        let screen = Screen([note("a", age: 1), note("b achada", age: 2)])
        await screen.load()
        screen.model.query = "achada"
        await eventually { screen.model.hits != nil }
        screen.model.enter()
        #expect(screen.model.document?.text == "b achada")
        screen.close()
    }

    // MARK: Links and hand-off

    @Test func aLinkOpensTheNoteOrMakesIt() async {
        let first = note("# Um", age: 1), second = note("# Dois", age: 2), screen = Screen([first, second])
        await screen.load()
        screen.model.open(.note(title: "dois"))
        #expect(screen.model.document?.id == second.id)

        screen.model.open(.note(title: "Três"))
        #expect(screen.model.document?.text == "# Três\n\n")
        await eventually { screen.repository.log == ["save # Três\n\n"] }
        screen.close()
    }

    @Test func aLinkKeepsTheNoteAlone() async {
        let first = note("# Um", age: 1), second = note("# Dois", age: 2), screen = Screen([first, second], route: first.id)
        await screen.load()
        screen.model.open(.note(title: "Dois"))
        #expect(screen.notch.state.route == .notes(note: second.id))
        screen.close()
    }

    @Test func handsTheNoteToTheAssistant() async {
        let screen = Screen([note("# Plano\nO beta atrasou")])
        await screen.load()
        screen.model.askAssistant()
        let draft = screen.services.handoff.take()
        #expect(draft?.sendsNow == false)
        #expect(draft?.text.contains("Plano") == true)
        #expect(draft?.context.notes.first?.contains("O beta atrasou") == true)
        #expect(screen.notch.state.route == .assistant(conversation: nil))
        screen.close()
    }

    @Test func aPastedImageThatIsNotOneIsExplained() async {
        let screen = Screen([note("a")])
        await screen.load()
        #expect(screen.model.saveImage(Data("texto".utf8)) == nil)
        #expect(screen.model.toast != nil)
        screen.close()
    }

    /// The file window belongs to macOS, so whoever sees the screen in the call sees it too.
    @Test func theFileWindowAsksFirstDuringACall() async {
        let system = PickerSystem()
        let screen = Screen([note("a")]) {
            $0.system = system
            $0.meetingControl = DemoMeetingControl(live: nil, detected: DetectedMeeting(bundleID: "us.zoom.xos", appName: "Zoom"))
        }
        await screen.load()
        let model = screen.model, pickImage = model.editorHooks.pickImage
        var pick = Task { await pickImage?() }
        await eventually { model.confirmsPicker }
        model.confirmsPicker = false
        _ = await pick.value
        #expect(system.picks == 0)

        pick = Task { await pickImage?() }
        await eventually { model.confirmsPicker }
        // The order of the confirmation itself.
        model.confirmsPicker = false
        model.answerPicker(true)
        _ = await pick.value
        #expect(system.picks == 1)

        pick = Task { await pickImage?() }
        await eventually { model.confirmsPicker }
        screen.close()
        _ = await pick.value
        #expect(system.picks == 1)
    }

    @Test func theFileWindowOpensAtOnceOutsideCalls() async {
        let system = PickerSystem()
        let screen = Screen([note("a")]) {
            $0.system = system
            $0.meetingControl = DemoMeetingControl(live: nil)
        }
        await screen.load()
        _ = await screen.model.editorHooks.pickImage?()
        #expect(system.picks == 1)
        #expect(!screen.model.confirmsPicker)
        screen.close()
    }
}
