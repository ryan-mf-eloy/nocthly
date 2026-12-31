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

    /// "+", then the search, then an arrow: what is typed next still belongs to the search.
    @Test func aRequestForTheKeyboardIsAnsweredOnce() async {
        let screen = Screen([note("a", age: 1), note("b", age: 2)])
        await screen.load()
        #expect(!screen.model.awaitsEditor)
        screen.model.create()
        #expect(screen.model.awaitsEditor)
        screen.model.editorTookFocus()
        screen.model.move(by: 1)
        #expect(screen.model.document?.text == "a" && !screen.model.awaitsEditor)
        screen.model.enter()
        #expect(screen.model.awaitsEditor)
        screen.close()
    }

    @Test func lookingForWordsInTheNoteBringsTheKeyboard() async {
        let screen = Screen([note("a")])
        await screen.load()
        #expect(!screen.notch.hasKeyboard)
        screen.model.find()
        #expect(screen.notch.hasKeyboard && screen.notch.state.route == .notes(note: nil))
        #expect(screen.model.document?.text == "a")
        screen.close()
    }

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

    @Test func aNoteFromElsewhereIsShownAlone() async {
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
        screen.close()
    }

    @Test func theListStaysFoldedUntilItIsBroughtBack() async {
        let first = note("a", age: 1), second = note("b", age: 2)
        let screen = Screen([first, second])
        await screen.load()
        #expect(screen.model.isListVisible)
        screen.model.toggleList()
        #expect(!screen.model.isListVisible)
        await screen.reopen()
        #expect(!screen.model.isListVisible)

        // With the list folded, a note from elsewhere leaves nothing for Esc to undo.
        screen.notch.send(.open(.notes(note: second.id)))
        screen.model.follow(screen.notch.state.route)
        #expect(screen.model.document?.id == second.id)
        #expect(screen.notch.state.route == .notes(note: nil))
        screen.model.toggleList()
        #expect(screen.model.isListVisible)
        screen.close()
    }

    @Test func theChoiceOutlivesTheApp() throws {
        let name = "nocthly.notes-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let services = AppServices.demo(isEmpty: true)
        #expect(NotesSession(services, defaults: defaults).showsList)
        NotesSession(services, defaults: defaults).showsList = false
        #expect(!NotesSession(services, defaults: defaults).showsList)
    }

    @Test func theListGivesWayToAWideTextOnce() async {
        let table = note("# Preços\n| a | b | c |\n|--|--|--|\n| 1 | 2 | 3 |", age: 1), plain = note("b", age: 2)
        let screen = Screen([table, plain])
        await screen.load()
        screen.model.makeRoom()
        #expect(!screen.model.isListVisible)
        #expect(screen.model.session.showsList)
        screen.model.toggleList()
        screen.model.makeRoom()
        #expect(screen.model.isListVisible)
        screen.model.select(plain.id)
        screen.model.makeRoom()
        #expect(screen.model.isListVisible)
        screen.close()
    }

    @Test func aSearchShowsWhatItFindsWithTheListFolded() async {
        let screen = Screen([note("a", age: 1), note("b achada", age: 2)])
        await screen.load()
        screen.model.toggleList()
        screen.model.query = "achada"
        #expect(screen.model.isListVisible)
        await eventually { screen.titles == ["b achada"] }
        screen.model.enter()
        #expect(screen.model.document?.text == "b achada")
        #expect(screen.model.query.isEmpty)
        #expect(!screen.model.isListVisible)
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
        await eventually { screen.model.document?.failure != nil }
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
        #expect(screen.notch.hasKeyboard)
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
        // A test beside this one may be quitting, which tries again what failed in every session.
        await screen.model.session.saver.finish()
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

    // MARK: The AI while the person is elsewhere

    @Test func whatTheAIWritesWaitsForThePersonToComeBack() async {
        let first = note("texto ruim", age: 1), second = note("b", age: 2)
        let screen = Screen([first, second], text: FakeWriter(pieces: ["texto bom"]))
        await screen.load()
        let document = screen.model.document
        document?.assist.run(.improve)
        screen.model.select(second.id)
        await eventually { if case .ready = document?.assist.stage { true } else { false } }
        #expect(screen.repository.log.isEmpty)

        await screen.reopen()
        screen.model.select(first.id)
        #expect(screen.model.document === document)
        #expect(document?.assist.isUnfinished == true)
        await NotesActions.finishSaving()
        #expect(screen.repository.stored(first.id)?.body == "texto ruim")
        screen.model.document?.assist.close()
        screen.close()
    }

    @Test func aTypedRequestGivesTheKeyboardBack() async {
        let screen = Screen([note("texto")], text: FakeWriter(hangs: true))
        await screen.load()
        screen.model.openAssist()
        screen.notch.send(.borrowKeyboard)
        screen.model.submitRequest()
        #expect(screen.notch.hasKeyboard)
        screen.model.document?.assist.request = "mais curto"
        screen.model.submitRequest()
        #expect(!screen.notch.hasKeyboard)
        #expect(screen.model.document?.assist.stage == .writing)
        screen.model.document?.assist.close()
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

    @Test func deletingTheLastNoteLeavesABlankPage() async {
        let only = note("a"), screen = Screen([only])
        await screen.load()
        screen.model.delete(only.id)
        #expect(screen.model.document?.isBlank == true)
        #expect(screen.model.items.isEmpty)
        #expect(!screen.model.isListVisible)
        screen.model.restore(only, reopens: true)
        #expect(screen.model.document?.text == "a")
        #expect(screen.model.isListVisible)
        await screen.model.session.saver.finish()
        #expect(screen.titles == ["a"])
        screen.close()
    }

    @Test func aScreenWithoutNotesIsABlankPageThatIsNotKept() async {
        let screen = Screen()
        await screen.load()
        #expect(screen.model.document?.isBlank == true)
        #expect(!screen.notch.hasKeyboard)
        screen.model.document?.edit("primeira")
        await eventually { screen.repository.log == ["save primeira"] }
        // The list does not push the text aside while it is being written.
        #expect(screen.model.hasList)
        #expect(!screen.model.isListVisible)
        screen.model.toggleList()
        #expect(screen.model.isListVisible)
        screen.close()

        let other = Screen()
        await other.load()
        other.close()
        await other.model.session.saver.finish()
        #expect(other.repository.log.isEmpty)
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

    @Test func whatDoesNotExistCanBeMadeFromTheSearch() async {
        let screen = Screen([note("# Plano\nlançar o beta", age: 1)])
        await screen.load()
        screen.model.query = "plano"
        await eventually { screen.model.hits != nil }
        #expect(screen.model.titleToCreate == nil)
        screen.model.query = "beta"
        await eventually { screen.model.titleToCreate == "beta" }
        screen.model.query = "orçamento"
        await eventually { screen.model.hits?.isEmpty == true }
        screen.model.enter()
        #expect(screen.model.document?.headline.title == "orçamento")
        #expect(screen.model.query.isEmpty)
        #expect(screen.model.focusRequest.target == .editor)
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

    @Test func aLinkHasAWayBack() async {
        let notes = [note("# Um", age: 1), note("# Dois", age: 2), note("# Três", age: 3)], screen = Screen(notes)
        await screen.load()
        #expect(screen.model.previous == nil)
        screen.model.open(.note(title: "Dois"))
        screen.model.open(.note(title: "Quatro"))
        #expect(screen.model.previous?.headline.title == "Dois")
        screen.model.goBack()
        #expect(screen.model.document?.id == notes[1].id)
        #expect(screen.model.previous?.headline.title == "Um")
        screen.model.goBack()
        #expect(screen.model.document?.id == notes[0].id)
        #expect(screen.model.previous == nil)

        // Choosing another note starts again.
        screen.model.open(.note(title: "Dois"))
        screen.model.pick(notes[2].id)
        #expect(screen.model.previous == nil)
        screen.close()
    }

    @Test func aNoteGoesToAServiceThroughTheAssistant() async {
        let screen = Screen([note("# Plano\nO beta atrasou")])
        await screen.load()
        let notion = ConnectionConfig(name: "Notion", catalogID: "notion", transport: .http(url: URL(filePath: "/")))
        screen.model.send(to: NoteDestination(config: notion, name: "Notion"))
        let draft = screen.services.handoff.take()
        // The person reads it before anything goes out.
        #expect(draft?.sendsNow == false)
        #expect(draft?.text.contains("Notion") == true)
        #expect(draft?.context.notes.first?.contains("O beta atrasou") == true)

        // With two accounts the assistant is told which one, and the person reads it.
        screen.model.send(to: NoteDestination(config: notion, name: "Notion", account: "bia@example.com"))
        #expect(screen.services.handoff.take()?.text.contains("bia@example.com") == true)
        screen.close()
    }

    @Test func onlyOffersConnectedServicesThatHoldTexts() async {
        let screen = Screen([note("a")])
        for (name, id) in [("Granola", "granola"), ("Slack", "slack"), ("Notion", "notion")] {
            let url = URL(filePath: "/")
            try? await screen.services.connections.save(ConnectionConfig(name: name, catalogID: id, transport: .http(url: url)), secret: nil)
        }
        let following = Task { await screen.model.followConnections() }
        await eventually { screen.model.destinations.map(\.name) == ["Notion", "Slack"] }
        following.cancel()
        screen.close()
    }

    @Test func offersEachAccountOfAService() async throws {
        let entry = CatalogEntry(
            id: "gmail", name: "Gmail", summary: BilingualText("", ""), transport: .http(url: try #require(URL(string: "https://mail.example.com/mcp"))),
            auth: .oauth, signIn: .oneClick, helpURL: URL(filePath: "/"), symbol: "envelope"
        )
        let screen = Screen([note("a")]) { $0.connections = ConnectionsOfACatalogue(entries: [entry]) }
        for name in ["Gmail", "Casa"] {
            try await screen.services.connections.save(ConnectionConfig(name: name, catalogID: "gmail", transport: entry.transport), secret: nil)
        }
        let following = Task { await screen.model.followConnections() }
        await eventually { screen.model.destinations.filter { $0.name == "Gmail" }.map(\.account) == ["Gmail", "Casa"] }
        following.cancel()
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
