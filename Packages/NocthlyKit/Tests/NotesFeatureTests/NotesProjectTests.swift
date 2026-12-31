import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyEditor
@testable import NotesFeature
import Testing

private let aurora = Project(name: "Aurora"), casa = Project(name: "Casa")

/// Two projects, over the notes of the screen.
private struct Shelf: ProjectsRepository {
    let notes: RecordingNotes
    var fails = false
    func projects() -> [Project] { [aurora, casa] }
    func project(id: UUID) -> Project? { projects().first { $0.id == id } }
    func save(_ project: Project) {}
    func delete(id: UUID) {}
    func items(in projectID: UUID, limit: Int) -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) throws {
        if fails { throw TestFailure() }
        if case .note(let id) = item { notes.changeOutside { $0[id]?.projectID = projectID } }
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

@MainActor
@Suite struct NotesProjectTests {
    private func written(_ body: String, age: TimeInterval = 0, in project: Project?) -> Note {
        var note = note(body, age: age)
        note.projectID = project?.id
        return note
    }

    private func screen(_ notes: [Note], using project: Project? = nil, route: UUID? = nil, fails: Bool = false) async -> Screen {
        let screen = Screen(notes, route: route) { services, repository in
            services.projects = Shelf(notes: repository, fails: fails)
            services.projectDesk = ProjectDesk(services.projects)
        }
        await screen.services.projectDesk.reload()
        screen.services.projectDesk.use(project?.id)
        await screen.load()
        return screen
    }

    private func use(_ project: Project?, on screen: Screen) {
        screen.services.projectDesk.use(project?.id)
        screen.model.followProject()
    }

    @Test func theListIsOfTheProjectInUse() async {
        let screen = await screen([written("a", age: 1, in: aurora), written("b", age: 2, in: casa), written("c", age: 3, in: nil)])
        #expect(screen.titles == ["a", "b", "c"])
        #expect(screen.model.visibleItems.map { screen.model.project(of: $0)?.name } == ["Aurora", "Casa", nil])
        use(casa, on: screen)
        #expect(screen.titles == ["b"])
        #expect(screen.model.visibleItems.allSatisfy { screen.model.project(of: $0) == nil })
        screen.close()
    }

    @Test func whatIsOpenStaysOpenAndSoDoesItsText() async {
        let screen = await screen([written("a", age: 1, in: aurora), written("b", age: 2, in: casa)])
        #expect(screen.model.document?.text == "a")
        screen.model.document?.edit("a mais")
        use(casa, on: screen)
        #expect(screen.model.document?.text == "a mais")
        await eventually { screen.repository.log.contains("save a mais") }
        await screen.model.reload()
        // It is not in the list, which is not the same as gone.
        #expect(screen.model.document?.text == "a mais" && screen.titles == ["b"])
        #expect(screen.model.toast == nil)
        screen.close()
    }

    @Test func whatIsWrittenIsBornInTheProject() async throws {
        let screen = await screen([written("a", in: aurora)], using: casa)
        // Nothing of this project yet: a blank page, without a list.
        #expect(!screen.model.hasList && screen.model.document?.isBlank == true)
        screen.model.document?.edit("primeira")
        await eventually { screen.titles == ["primeira"] }
        await eventually { screen.model.document.flatMap { screen.repository.stored($0.id) }?.projectID == casa.id }
        screen.model.create(title: "segunda")
        await eventually { screen.model.document.flatMap { screen.repository.stored($0.id) }?.projectID == casa.id }
        screen.close()
    }

    @Test func aBlankPageGoesAlongWithTheProject() async {
        let screen = await screen([written("a", in: aurora)], using: casa)
        #expect(screen.model.document?.isBlank == true)
        use(nil, on: screen)
        // There are notes to show again.
        #expect(screen.model.document?.text == "a")
        screen.model.create()
        use(casa, on: screen)
        #expect(screen.model.document?.isBlank == true && screen.model.document?.note.projectID == casa.id)
        screen.close()
    }

    @Test func aNoteMadeByALinkStaysWithTheOneThatPointsToIt() async {
        let screen = await screen([written("a [[plano]]", in: aurora)])
        screen.model.follow(NoteLink("plano"))
        #expect(screen.model.document?.note.projectID == aurora.id)
        screen.close()
    }

    @Test func aLinkFindsTheNoteOfItsOwnProjectFirst() async {
        let mine = written("# Decisões\nda Aurora", age: 500, in: aurora), theirs = written("# Decisões\nda Casa", age: 10, in: casa)
        let screen = await screen([written("a [[Decisões]]", in: aurora), mine, theirs])
        screen.model.follow(NoteLink("Decisões"))
        #expect(screen.model.document?.id == mine.id)
        screen.close()
        // One written on purpose still leads out of the project.
        let other = await self.screen([written("a [[Decisões]]", in: aurora), theirs], using: aurora)
        other.model.follow(NoteLink("Decisões"))
        #expect(other.model.document?.id == theirs.id)
        other.close()
    }

    @Test func linksAreOfferedToWhatTheListShows() async {
        let screen = await screen([written("a", age: 1, in: aurora), written("plano da Aurora", age: 2, in: aurora), written("plano da Casa", age: 3, in: casa)])
        #expect(screen.model.linkSuggestions(for: "plano").map(\.title) == ["plano da Aurora", "plano da Casa"])
        use(aurora, on: screen)
        #expect(screen.model.linkSuggestions(for: "plano").map(\.title) == ["plano da Aurora"])
        screen.close()
    }

    @Test func aSearchLooksInTheProject() async {
        let screen = await screen([written("plano a", age: 1, in: aurora), written("plano b", age: 2, in: casa)], using: casa)
        screen.model.query = "plano"
        await eventually { screen.model.hits != nil }
        #expect(screen.titles == ["plano b"])
        use(aurora, on: screen)
        await eventually { screen.titles == ["plano a"] }
        screen.close()
    }

    @Test func movingHappensAtOnceAndCanBeUndone() async throws {
        let screen = await screen([written("a", age: 1, in: aurora), written("b", age: 2, in: aurora)], using: aurora)
        let id = try #require(screen.model.document?.id)
        screen.model.move(id, to: casa.id)
        #expect(screen.titles == ["b"] && screen.model.document?.id == id)
        await eventually { screen.repository.stored(id)?.projectID == casa.id }
        #expect(screen.model.toast != nil)
        screen.model.move(id, to: aurora.id)
        await eventually { screen.repository.stored(id)?.projectID == aurora.id }
        #expect(screen.titles == ["a", "b"])
        screen.close()
    }

    @Test func aMoveThatFailsPutsTheNoteBack() async throws {
        let screen = await screen([written("a", in: aurora)], fails: true)
        let id = try #require(screen.model.document?.id)
        screen.model.move(id, to: casa.id)
        await eventually { screen.model.visibleItems.first?.note.projectID == aurora.id }
        #expect(screen.model.document?.note.projectID == aurora.id)
        screen.close()
    }

    @Test func deletingAndBringingBackKeepsTheProject() async throws {
        let screen = await screen([written("a", in: aurora)])
        let note = try #require(screen.model.document?.current)
        screen.model.delete(note.id)
        await eventually { screen.repository.stored(note.id) == nil }
        screen.model.restore(note, reopens: true)
        await eventually { screen.repository.stored(note.id)?.projectID == aurora.id }
        screen.close()
    }

    @Test func theOtherVersionOfANoteStaysInItsProject() async throws {
        let screen = await screen([written("a", in: aurora)])
        let id = try #require(screen.model.document?.id)
        screen.model.document?.edit("a daqui")
        screen.repository.state.withLock { $0.notes[id]?.body = "a de fora" }
        await eventually { screen.repository.state.withLock { $0.notes.count } == 2 }
        #expect(screen.repository.state.withLock { $0.notes.values.allSatisfy { $0.projectID == aurora.id } })
        screen.close()
    }

    @Test func aQuestionAboutANoteIsAskedInItsProject() async {
        let screen = await screen([written("a", in: aurora)])
        screen.model.askAssistant()
        #expect(screen.services.handoff.take()?.context.projectID == aurora.id)
        screen.close()
    }
}
