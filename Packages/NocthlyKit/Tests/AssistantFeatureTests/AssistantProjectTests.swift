@testable import AssistantFeature
import Foundation
import NocthlyCore
import NocthlyDemo
import Testing

private let aurora = Project(name: "Aurora"), casa = Project(name: "Casa")
private let now = Date(timeIntervalSince1970: 1_800_000_000)

private struct Refused: Error {}

/// Two projects that cannot move anything.
private struct LockedProjects: ProjectsRepository {
    func projects() -> [Project] { [aurora, casa] }
    func project(id: UUID) -> Project? { projects().first { $0.id == id } }
    func save(_ project: Project) {}
    func delete(id: UUID) {}
    func items(in projectID: UUID, limit: Int) -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) throws { throw Refused() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

@MainActor
struct AssistantProjectTests {
    private let repository = DemoConversations(isEmpty: true)
    private let assistant: ScriptedAssistant
    private let services: AppServices
    private let notch = NotchModel()
    private let session: AssistantSession
    private var desk: ProjectDesk { services.projectDesk }

    init() async {
        self.init(projects: nil)
        await services.projectDesk.reload()
    }

    private init(projects: (any ProjectsRepository)?) {
        assistant = ScriptedAssistant(repository)
        var services = AppServices.demo(isEmpty: true)
        services.assistant = assistant
        services.conversations = repository
        services.projects = projects ?? DemoProjects([aurora, casa], conversations: repository)
        services.projectDesk = ProjectDesk(services.projects)
        self.services = services
        session = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { now })
        notch.send(.open(.assistant(conversation: nil)))
        session.start()
        session.show(nil)
    }

    private func wait(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    /// Asks, waits for the answer to end and returns its conversation.
    private func ask(_ draft: AssistantDraft) async throws -> AssistantThread {
        let count = assistant.sent.count
        session.accept(draft)
        await wait { assistant.sent.count == count + 1 }
        let thread = try #require(session.running.last)
        assistant.sent[count].continuation.finish()
        await wait { !thread.isRunning }
        await thread.refresh()
        return thread
    }

    private func stored(in project: Project?, title: String = "Stored", age: TimeInterval = 0) -> UUID {
        let date = now.addingTimeInterval(-age), conversation = Conversation(title: title, createdAt: date, updatedAt: date, projectID: project?.id)
        repository.save(conversation)
        repository.save(.user(title), in: conversation.id)
        return conversation.id
    }

    // MARK: The conversation

    @Test func aNewConversationIsBornInTheProjectInUseAndStaysThere() async throws {
        desk.use(aurora.id)
        #expect(session.fresh.projectID == aurora.id)
        desk.use(casa.id)
        #expect(session.fresh.projectID == casa.id)
        let thread = try await ask(AssistantDraft(text: "Hello", sendsNow: true))
        #expect(assistant.sent.last?.context.projectID == casa.id)
        #expect(repository.conversation(id: thread.id)?.projectID == casa.id)
        // The next one follows what is in use. This one does not.
        desk.use(nil)
        #expect(thread.projectID == casa.id)
        #expect(session.fresh.projectID == nil)
        thread.ask("And then?")
        await wait { assistant.sent.count == 2 }
        #expect(assistant.sent.last?.context.projectID == casa.id)
    }

    @Test func aStoredConversationKeepsItsOwnWhateverIsInUse() async {
        desk.use(casa.id)
        let own = session.thread(for: stored(in: aurora)), everything = session.thread(for: stored(in: nil))
        await own.load()
        await everything.load()
        #expect(own.projectID == aurora.id)
        #expect(everything.projectID == nil)
    }

    @Test func aQuestionFromAnotherScreenGoesWhereItCameFrom() async throws {
        desk.use(casa.id)
        let thread = try await ask(AssistantDraft(text: "About Aurora", context: AssistantContext(projectID: aurora.id), sendsNow: true))
        #expect(thread.projectID == aurora.id)
        #expect(desk.current == casa)
        // Without saying, it goes into the one in use.
        #expect(try await ask(AssistantDraft(text: "Something else", sendsNow: true)).projectID == casa.id)
    }

    @Test func askingAboutAProjectWaitsInItUntilOneIsUsed() {
        session.accept(AssistantDraft(context: AssistantContext(projectID: aurora.id)))
        #expect(session.fresh.projectID == aurora.id)
        desk.use(casa.id)
        #expect(session.fresh.projectID == casa.id)
        // The next new conversation does not remember a choice nobody wrote anything for.
        session.fresh.choose(nil)
        #expect(session.fresh.projectID == nil)
        session.startNew()
        #expect(session.fresh.projectID == casa.id)
        session.fresh.choose(aurora.id)
        session.fresh.draft.text = "Half a question"
        session.startNew()
        #expect(session.fresh.projectID == aurora.id)
    }

    @Test func aSuggestionIsAskedWhereItIsShown() async {
        desk.use(aurora.id)
        // Seeing everything was chosen for this conversation only.
        session.fresh.choose(nil)
        session.ask(Suggestion(id: "s", title: "t", question: "q"))
        await wait { assistant.sent.count == 1 }
        #expect(assistant.sent.last?.context.projectID == nil)
        #expect(session.running.last?.projectID == nil)
    }

    // MARK: Moving

    @Test func movingChangesWhatTheNextQuestionReaches() async throws {
        let id = stored(in: aurora), thread = session.thread(for: id)
        await thread.load()
        try await thread.move(to: casa.id)
        #expect(repository.conversation(id: id)?.projectID == casa.id)
        thread.ask("And now?")
        await wait { assistant.sent.count == 1 }
        #expect(assistant.sent.last?.context.projectID == casa.id)
    }

    @Test func aConversationMovedInTheListIsMovedOnScreenToo() async throws {
        let id = stored(in: aurora), thread = session.thread(for: id), history = HistoryModel(services: services, now: { now })
        await thread.load()
        let undo = try await history.move(try #require(repository.conversation(id: id)), to: nil)
        await wait { thread.projectID == nil }
        try await undo()
        await wait { thread.projectID == aurora.id }
    }

    @Test func aMoveThatFailedChangesNothing() async {
        let locked = AssistantProjectTests(projects: LockedProjects())
        await locked.desk.reload()
        let thread = locked.session.thread(for: locked.stored(in: aurora))
        await thread.load()
        await #expect(throws: Refused.self) { try await thread.move(to: casa.id) }
        #expect(thread.projectID == aurora.id)
    }

    // MARK: The past ones

    @Test func theHistoryIsOfTheProjectInUse() async {
        _ = stored(in: aurora, title: "a", age: 1)
        _ = stored(in: casa, title: "b", age: 2)
        _ = stored(in: nil, title: "c", age: 3)
        let history = HistoryModel(services: services, now: { now })
        var shown: [Conversation] { history.groups.flatMap(\.conversations) }
        await history.load()
        #expect(shown.map(\.title) == ["a", "b", "c"])
        #expect(shown.map { history.project(of: $0)?.name } == ["Aurora", "Casa", nil])
        desk.use(casa.id)
        await history.load()
        #expect(shown.map(\.title) == ["b"])
        // Its name is already in the header.
        #expect(shown.allSatisfy { history.project(of: $0) == nil })
    }

    // MARK: Suggestions

    @Test func suggestionsComeOnlyFromTheProject() async {
        var services = AppServices.demo()
        let launch = DemoData.launchProjectID, client = DemoData.clientProjectID
        services.meetingControl = DemoMeetingControl(live: DemoData.live, projects: [DemoData.events[2].id: client])
        func facts(_ id: UUID, connections: [UUID]? = nil) async -> Suggestion.Facts {
            await Suggestion.Facts(services: services, project: Project(id: id, name: "", connections: connections), now: DemoData.now)
        }
        let inLaunch = await facts(launch, connections: [DemoData.notionID]), inClient = await facts(client, connections: [])
        #expect(inLaunch.live != nil)
        #expect(inLaunch.events.isEmpty)
        #expect(inLaunch.connections.map(\.id) == [DemoData.notionID])
        #expect(!inLaunch.notes.isEmpty && inLaunch.notes.allSatisfy { $0.projectID == launch })
        #expect(inClient.live == nil)
        #expect(inClient.meetings.isEmpty)
        #expect(inClient.events.map(\.id) == [DemoData.events[2].id])
        #expect(inClient.connections.isEmpty)
        let everything = await Suggestion.Facts(services: services, project: nil, now: DemoData.now)
        #expect(everything.live != nil && everything.events.count > 1 && everything.connections.count > 1)
    }
}
