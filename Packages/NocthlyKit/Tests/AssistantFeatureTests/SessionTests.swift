import Foundation
import NocthlyCore
import NocthlyDemo
import Synchronization
import Testing
@testable import AssistantFeature

/// An assistant whose turns are written by the test. It saves like the real one: the question first, under its own id.
final class ScriptedAssistant: AssistantService {
    struct Sent: Sendable {
        var text: String
        var conversation: UUID
        var context: AssistantContext
        var continuation: AsyncThrowingStream<AssistantUpdate, any Error>.Continuation
    }

    let repository: DemoConversations
    /// Fails before anything is saved, like a missing key.
    let savesQuestions: Bool
    private let turns = Mutex<[Sent]>([])
    private let stops = Mutex(0)

    init(_ repository: DemoConversations, savesQuestions: Bool = true) {
        self.repository = repository
        self.savesQuestions = savesQuestions
    }

    var sent: [Sent] { turns.withLock { $0 } }
    var stopped: Int { stops.withLock { $0 } }

    func send(_ text: String, in conversationID: UUID, context: AssistantContext) -> AsyncThrowingStream<AssistantUpdate, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: AssistantUpdate.self, throwing: (any Error).self)
        if savesQuestions {
            if repository.conversation(id: conversationID) == nil { repository.save(Conversation(id: conversationID, title: text, projectID: context.projectID)) }
            repository.save(.user(text), in: conversationID)
        }
        continuation.onTermination = { [weak self] in if case .cancelled = $0 { self?.stops.withLock { $0 += 1 } } }
        turns.withLock { $0.append(Sent(text: text, conversation: conversationID, context: context, continuation: continuation)) }
        return stream
    }
}

@MainActor
struct SessionTests {
    private let repository = DemoConversations(isEmpty: true)
    private let assistant: ScriptedAssistant
    private let services: AppServices
    private let notch = NotchModel()
    private let session: AssistantSession

    init() {
        assistant = ScriptedAssistant(repository)
        var services = AppServices.demo(isEmpty: true)
        services.assistant = assistant
        services.conversations = repository
        services.connections = DemoConnections(DemoData.connections)
        self.services = services
        session = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { Date() })
        notch.send(.open(.assistant(conversation: nil)))
        session.start()
        session.show(nil)
    }

    private func wait(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    /// Asks, and waits until the assistant has the question.
    private func ask(_ text: String, context: AssistantContext = AssistantContext()) async -> AssistantThread {
        let count = assistant.sent.count
        session.accept(AssistantDraft(text: text, context: context, sendsNow: true))
        await wait { assistant.sent.count == count + 1 }
        return session.running.last ?? session.fresh
    }

    private func answer(_ text: String, id: UUID = UUID(), turn: Int = 0) {
        assistant.sent[turn].continuation.yield(.message(ChatMessage(id: id, role: .assistant, parts: [.text(text)])))
    }

    private func finish(_ reason: StopReason = .endTurn, turn: Int = 0) {
        assistant.sent[turn].continuation.yield(.finished(reason))
        assistant.sent[turn].continuation.finish()
    }

    // MARK: What it knows

    /// Reads nothing. Counts how many times it was asked to look at the disk.
    private final class CountedKnowledge: KnowledgeService {
        let looks = Mutex(0)
        func sources(in projectID: UUID?) -> [KnowledgeSource] { [] }
        func add(_ url: URL, projectID: UUID?) {}
        func save(text: String, titled title: String, id: UUID?, projectID: UUID?) {}
        func text(of id: UUID) -> String? { nil }
        func delete(id: UUID) {}
        func refresh() { looks.withLock { $0 += 1 } }
        func readAgain(id: UUID) {}
        func search(_ query: String, in projectID: UUID?, limit: Int) -> [KnowledgePassage] { [] }
        func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    }

    @Test func openingLooksAtTheDiskOnceAndNotAtEachConversation() async {
        var services = services
        let knowledge = CountedKnowledge()
        services.knowledge = knowledge
        let session = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { Date() })
        session.show(nil)
        await wait { knowledge.looks.withLock { $0 } == 1 }
        session.show(UUID())
        session.hide()
        session.show(nil)
        await wait { knowledge.looks.withLock { $0 } == 2 }
    }

    // MARK: Turns

    @Test func aQuestionOpensItsOwnConversation() async {
        let first = session.fresh
        let thread = await ask("Hello")
        #expect(thread === first)
        #expect(session.fresh !== first)
        #expect(notch.state.route == .assistant(conversation: thread.id))
        #expect(session.thread(for: thread.id) === thread)
        #expect(session.activity == .agentWorking(conversation: thread.id, label: L("Pensando", "Thinking")))

        let id = UUID()
        answer("He", id: id)
        answer("Hello there", id: id)
        await wait { thread.turns.last?.answer == "Hello there" }
        #expect(thread.turns.count == 1)
        #expect(session.activity == .agentWorking(conversation: thread.id, label: L("Escrevendo a resposta", "Writing the answer")))
        finish()
        await wait { !thread.isRunning }
        #expect(thread.outcome == nil)
        #expect(session.activity == nil)
        #expect(!session.hasNews)
    }

    @Test func toolsGoFromRunningToAWidget() async {
        let thread = await ask("Search")
        let call = ToolCall(id: "call_1", name: "notion_search", arguments: ["query": "launch"])
        assistant.sent[0].continuation.yield(.toolStarted(call, DemoData.notionTool))
        await wait { thread.turns.last?.tools.first?.state == .running }
        #expect(session.activity == .agentWorking(conversation: thread.id, label: L("Buscando no Notion", "Searching Notion")))
        // The message with the call can come after the tool started; it is still one tool.
        assistant.sent[0].continuation.yield(.message(ChatMessage(role: .assistant, parts: [.toolCall(call)])))
        assistant.sent[0].continuation.yield(.toolFinished(DemoData.searchResult, DemoData.listWidget))
        await wait { thread.turns.last?.tools.first?.state == .done }
        #expect(thread.turns.last?.tools.count == 1)
        #expect(thread.turns.last?.tools.first?.widget == DemoData.listWidget)
    }

    @Test func stoppingKeepsWhatWasWritten() async {
        let thread = await ask("Search")
        answer("Half")
        assistant.sent[0].continuation.yield(.toolStarted(ToolCall(id: "1", name: "notes_search", arguments: [:]), nil))
        await wait { thread.turns.last?.tools.isEmpty == false }
        thread.stop()
        #expect(!thread.isRunning)
        #expect(thread.outcome == .stopped)
        #expect(thread.turns.last?.answer == "Half")
        #expect(thread.turns.last?.tools.first?.state == .cancelled)
        await wait { assistant.stopped == 1 }
        answer("Late")
        try? await Task.sleep(for: .milliseconds(20))
        #expect(thread.turns.last?.answer == "Half")
    }

    @Test func anErrorSaysWhereToGo() async {
        let thread = await ask("Hello")
        assistant.sent[0].continuation.finish(throwing: AgentError.missingKey(.anthropicAPI))
        await wait { !thread.isRunning }
        guard case .failed(let message, let needsSettings) = thread.outcome else {
            Issue.record("no error")
            return
        }
        #expect(needsSettings)
        #expect(message == AgentError.missingKey(.anthropicAPI).localizedDescription)
        #expect(TurnOutcome(AgentError.overloaded) == .failed(message: AgentError.overloaded.localizedDescription, needsSettings: false))
    }

    @Test func aLongAnswerCanContinue() async {
        let thread = await ask("Write a lot")
        answer("One")
        finish(.maxTokens)
        await wait { thread.outcome == .cut }
        thread.ask("Go on")
        await wait { assistant.sent.count == 2 }
        #expect(thread.outcome == nil)
        #expect(thread.turns.map(\.question) == ["Write a lot", "Go on"])
    }

    @Test func retryReplacesTheAnswer() async {
        let context = AssistantContext(notes: ["Meeting"], images: [ImageAttachment(data: Data([1]), mimeType: "image/png")])
        let thread = await ask("Hello", context: context)
        answer("Bad")
        finish()
        await wait { !thread.isRunning }
        thread.retry()
        await wait { assistant.sent.count == 2 }
        #expect(assistant.sent[1].text == "Hello")
        #expect(assistant.sent[1].context == context)
        #expect(thread.turns.count == 1)
        #expect(thread.turns.last?.blocks.isEmpty == true)
        // The model must not see the question twice.
        #expect(repository.messages(in: thread.id).filter { $0.role == .user }.map(\.text) == ["Hello"])
    }

    @Test func retryAfterAFailureThatSavedNothingKeepsTheRest() async {
        let old = ChatMessage(role: .user, parts: [.text("Hello")], createdAt: Date().addingTimeInterval(-60))
        let reply = ChatMessage(role: .assistant, parts: [.text("Hi")], createdAt: Date().addingTimeInterval(-50))
        let failing = ScriptedAssistant(repository, savesQuestions: false)
        var services = services
        services.assistant = failing
        let session = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { Date() })
        let conversation = Conversation(title: "Old")
        repository.save(conversation)
        repository.save(old, in: conversation.id)
        repository.save(reply, in: conversation.id)
        let thread = session.thread(for: conversation.id)
        await thread.load()
        thread.ask("Hello")
        await wait { failing.sent.count == 1 }
        failing.sent[0].continuation.finish(throwing: AgentError.overloaded)
        await wait { !thread.isRunning }
        thread.retry()
        await wait { failing.sent.count == 2 }
        #expect(repository.messages(in: conversation.id) == [old, reply])
    }

    /// The first retry is stopped while it still waits for the stopped answer to be saved.
    @Test func retryingAfterAStoppedRetryReplacesTheAnswer() async {
        let clock = Mutex(Date())
        let session = AssistantSession(
            services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { clock.withLock { $0 } }, settling: .milliseconds(30)
        )
        let thread = session.fresh
        thread.ask("Hello")
        await wait { assistant.sent.count == 1 }
        thread.stop()
        clock.withLock { $0 += 60 }
        thread.retry()
        thread.stop()
        thread.retry()
        await wait { assistant.sent.count == 2 }
        #expect(repository.messages(in: thread.id).map(\.text) == ["Hello"])
    }

    @Test func editingReplacesTheQuestionAndGivesTheDraftBack() async {
        let thread = await ask("Helo")
        answer("Hi")
        finish()
        await wait { !thread.isRunning }
        thread.draft.text = "Next question"
        thread.beginEditing()
        #expect(thread.draft.text == "Helo")
        thread.endEditing()
        #expect(thread.draft.text == "Next question")
        thread.beginEditing()
        thread.draft.text = "Hello"
        thread.submit()
        #expect(thread.draft.text == "Next question")
        await wait { assistant.sent.count == 2 }
        #expect(thread.turns.map(\.question) == ["Hello"])
        #expect(repository.messages(in: thread.id).map(\.text) == ["Hello"])
    }

    /// Otherwise the edit would later replace the question that was asked in the meantime.
    @Test func askingSomethingElseLeavesTheEdit() async {
        let thread = await ask("Helo")
        answer("Hi. Want me to book 4 pm today?")
        finish()
        await wait { !thread.isRunning }
        thread.draft.text = "Next question"
        thread.beginEditing()
        thread.ask("Yes. Book 4 pm today.")
        await wait { assistant.sent.count == 2 }
        #expect(!thread.isEditing)
        #expect(thread.draft.text == "Next question")
        answer("Booked", turn: 1)
        finish(turn: 1)
        await wait { !thread.isRunning }
        thread.submit()
        await wait { assistant.sent.count == 3 }
        #expect(thread.turns.map(\.question) == ["Helo", "Yes. Book 4 pm today.", "Next question"])
    }

    @Test func aStoredConversationComesBackWithItsTools() async {
        repository.save(DemoData.conversation)
        for message in DemoData.messages { repository.save(message, in: DemoData.conversationID) }
        let session = AssistantSession(
            services: services, notch: notch, settings: SettingsStore(fileURL: nil), widget: { _, _, _ in DemoData.listWidget }, now: { Date() }
        )
        let thread = session.thread(for: DemoData.conversationID)
        #expect(thread.phase == .loading)
        await thread.load()
        #expect(thread.phase == .ready)
        #expect(thread.title == DemoData.conversation.title)
        #expect(thread.turns.first?.tools.first?.widget == DemoData.listWidget)
        #expect(thread.outcome == nil)

        repository.save(.user("And then?"), in: DemoData.conversationID)
        let again = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { Date() }).thread(for: DemoData.conversationID)
        await again.load()
        #expect(again.outcome == .unanswered)

        // The app closed in the middle of an answer.
        let half = ChatMessage(role: .assistant, parts: [.text("Then you")], createdAt: DemoData.now)
        repository.save(half, in: DemoData.conversationID)
        let cut = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), now: { Date() }).thread(for: DemoData.conversationID)
        await cut.load()
        #expect(cut.outcome == .stopped && cut.turns.last?.answer == "Then you")
        let gone = session.thread(for: UUID())
        await gone.load()
        #expect(gone.phase == .missing)
    }

    @Test func aConversationErasedElsewhereLeavesNothingBehind() async {
        let thread = await ask("Secret")
        answer("Very secret")
        await wait { thread.turns.last?.answer.isEmpty == false && thread.title == "Secret" }
        repository.delete(id: thread.id)
        await wait { thread.phase == .missing }
        #expect(thread.turns.isEmpty)
        #expect(thread.title.isEmpty)
        #expect(!thread.isRunning)
        await wait { assistant.stopped == 1 }
        #expect(notch.state.peeks.isEmpty)
    }

    @Test func theMarkOfAnErasedAnswerGoesWithIt() async {
        let thread = await ask("Secret")
        notch.send(.close)
        session.hide()
        answer("Very secret")
        finish()
        await wait { session.hasNews }
        #expect(notch.state.peeks.count == 1)
        repository.delete(id: thread.id)
        await wait { !session.hasNews }
        #expect(notch.state.peeks.isEmpty)
    }

    // MARK: Drafts

    @Test func aDraftWaitsInTheField() {
        session.fresh.draft.text = "Mine"
        session.accept(AssistantDraft(text: "Theirs", context: AssistantContext(notes: ["Note"])))
        #expect(session.fresh.draft.text == "Mine\nTheirs")
        #expect(session.fresh.draft.notes == ["Note"])
        #expect(assistant.sent.isEmpty)
    }

    @Test func aDraftSentAtOnceLeavesTheFieldAlone() async {
        session.fresh.draft.text = "Mine"
        let thread = await ask("Theirs", context: AssistantContext(notes: ["Meeting"], purpose: .meetingAnswer))
        #expect(session.fresh.draft.text == "Mine")
        #expect(thread !== session.fresh)
        #expect(notch.state.route == .assistant(conversation: thread.id))
        #expect(assistant.sent[0].context.purpose == .meetingAnswer)
    }

    // MARK: Out of sight

    @Test func anAnswerFinishedOutOfSightIsAnnounced() async {
        let thread = await ask("Hello")
        session.hide()
        notch.send(.close)
        answer("**Done** with it")
        finish()
        await wait { !thread.isRunning }
        #expect(session.hasNews)
        #expect(session.unread == [thread.id])
        #expect(notch.state.peeks.first?.route == .assistant(conversation: thread.id))
        #expect(notch.state.peeks.first?.message == "Done with it")
        notch.send(.open(.assistant(conversation: thread.id)))
        session.show(thread.id)
        #expect(!session.hasNews)
        #expect(notch.state.peeks.isEmpty)
    }

    @Test func approvalsWaitInOrderAndMarkTheirTool() async {
        let thread = await ask("Tell them")
        let call = DemoData.approval.call
        assistant.sent[0].continuation.yield(.toolStarted(call, DemoData.slackTool))
        await wait { thread.turns.last?.tools.isEmpty == false }

        let foreign = ApprovalRequest(tool: DemoData.notionTool, call: ToolCall(id: "x", name: "other", arguments: [:]), destination: "Notion")
        let first = Task { await services.approvals.decide(foreign) }
        await wait { session.approvals.count == 1 }
        let second = Task { await services.approvals.decide(DemoData.approval) }
        await wait { session.approvals.count == 2 }

        #expect(session.approvals.map(\.id) == [foreign.id, DemoData.approval.id])
        // The conversation on screen answers its own first.
        #expect(session.approvals(for: thread.id).map(\.id) == [DemoData.approval.id, foreign.id])
        #expect(session.approvals(for: UUID()).first?.id == foreign.id)
        #expect(thread.turns.last?.tools.first?.state == .waiting)
        #expect(notch.state.peeks.isEmpty)

        session.answer(DemoData.approval, .allowAlways)
        #expect(await second.value == .allowAlways)
        await wait { thread.turns.last?.tools.first?.state == .running }
        session.answer(foreign, .deny)
        #expect(await first.value == .deny)
    }

    @Test func approvalsReachThePersonWithThePanelClosed() async throws {
        session.hide()
        notch.send(.close)
        let decision = Task { await services.approvals.decide(DemoData.approval) }
        await wait { !notch.state.peeks.isEmpty }
        let peek = try #require(notch.state.peeks.first)
        #expect(peek.id == DemoData.approval.id)
        #expect(peek.duration == nil)
        #expect(peek.service?.lowercased() == "slack")
        #expect(session.hasNews)
        #expect(!session.perform(Peek.Action(id: "someone.else", title: ""), of: peek))

        // Looking at it puts the peek away, leaving without an answer brings it back.
        #expect(session.perform(peek.actions[0], of: peek))
        #expect(notch.state.isExpanded)
        session.show(nil)
        #expect(notch.state.peeks.isEmpty)
        notch.send(.close)
        session.hide()
        #expect(notch.state.peeks.map(\.id) == [peek.id])

        #expect(session.perform(peek.actions[1], of: peek))
        #expect(await decision.value == .deny)
        await wait { notch.state.peeks.isEmpty }
        #expect(!session.hasNews)
    }

    @Test func aCommandLineAgentsApprovalFindsItsTool() async {
        let thread = await ask("Tell them")
        let call = DemoData.approval.call
        assistant.sent[0].continuation.yield(.toolStarted(ToolCall(id: "toolu_9", name: call.name, arguments: call.arguments), DemoData.slackTool))
        await wait { thread.turns.last?.tools.isEmpty == false }
        #expect(session.thread(waitingFor: DemoData.approval) === thread)
    }

    /// Command-line agents ask through the bridge, which can be faster than their own report of the call.
    @Test func anApprovalThatComesBeforeItsToolFindsIt() async {
        let thread = await ask("Tell them")
        session.hide()
        notch.send(.close)
        let decision = Task { await services.approvals.decide(DemoData.approval) }
        await wait { notch.state.peeks.first?.route == .assistant(conversation: nil) }
        let call = DemoData.approval.call
        assistant.sent[0].continuation.yield(.toolStarted(ToolCall(id: "toolu_9", name: call.name, arguments: call.arguments), DemoData.slackTool))
        await wait { thread.turns.last?.tools.first?.state == .waiting }
        #expect(notch.state.peeks.map(\.route) == [.assistant(conversation: thread.id)])
        session.answer(DemoData.approval, .deny)
        #expect(await decision.value == .deny)
    }

    @Test func deletingStopsTheAnswer() async {
        let thread = await ask("Hello")
        session.forget(thread.id)
        #expect(!thread.isRunning)
        #expect(session.activity == nil)
        #expect(!session.hasNews)
        #expect(session.thread(for: thread.id) !== thread)
    }
}

/// Ready while it has a key.
private struct KeyedBackend: AgentBackend {
    let secrets: InMemorySecretStore
    var id: BackendID { .openAIAPI }
    var runsToolLoop: Bool { false }
    func availability() -> BackendAvailability { secrets.secret(for: id.rawValue) == nil ? .needsKey : .ready(detail: nil) }
    func models() -> [ModelInfo] { [] }
    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> { AsyncThrowingStream { $0.finish() } }
}

@MainActor
struct ModelChoicesTests {
    @Test func offersOnlyWhatIsReady() async {
        let settings = SettingsStore(fileURL: nil)
        let models = ModelChoices(backends: AppServices.demo().backends, settings: settings)
        #expect(models.canAnswer)
        await models.load()
        #expect(models.groups?.map(\.backend) == [.anthropicAPI, .claudeCLI, .appleOnDevice])
        #expect(models.title == L("Automático", "Automatic"))
        models.selection = ModelRef(backend: .claudeCLI, model: "opus")
        #expect(settings.settings.ai.models[.assistant]?.backend == .claudeCLI)
        #expect(models.title == "Claude Opus 5.6")
        #expect(models.current?.ref == models.selection)
        models.selection = nil
        #expect(settings.settings.ai.models[.assistant] == nil)
        #expect(models.current == nil)
    }

    @Test func effortBelongsToTheModel() {
        let settings = SettingsStore(fileURL: nil)
        let models = ModelChoices(backends: AppServices.demo().backends, settings: settings)
        // There is no model to give it to.
        models.effort = .high
        #expect(settings.settings.ai.efforts.isEmpty)
        let opus = ModelRef(backend: .claudeCLI, model: "opus"), other = ModelRef(backend: .anthropicAPI, model: "other")
        models.selection = opus
        models.effort = .high
        #expect(settings.settings.ai.efforts == [opus: .high])
        models.selection = other
        #expect(models.effort == nil)
        models.selection = opus
        #expect(models.effort == .high)
    }

    @Test func noProviderIsMissingBeforeItAnswered() async {
        let models = ModelChoices(backends: AppServices.demo().backends, settings: SettingsStore(fileURL: nil))
        #expect(models.providers.filter(\.isReady).count == AppServices.demo().backends.count)
        await models.load()
        #expect(models.providers.filter(\.isReady).map(\.id) == models.groups?.map(\.backend))
        #expect(models.providers.count == AppServices.demo().backends.count)
    }

    @Test func aKeyAddedOrRemovedCountsAtOnce() async {
        let secrets = InMemorySecretStore()
        let models = ModelChoices(
            backends: [DemoBackend(id: .claudeCLI, state: .ready(detail: nil)), KeyedBackend(secrets: secrets)], settings: SettingsStore(fileURL: nil)
        )
        await models.load()
        #expect(models.groups?.map(\.backend) == [.claudeCLI])
        secrets.setSecret("key", for: "openAIAPI")
        await models.load()
        #expect(models.groups?.map(\.backend) == [.claudeCLI, .openAIAPI])
        secrets.setSecret(nil, for: "openAIAPI")
        await models.load()
        #expect(models.groups?.map(\.backend) == [.claudeCLI])
    }

    @Test func knowsWhenNobodyCanAnswer() async {
        let models = ModelChoices(backends: [DemoBackend(id: .openAIAPI, state: .needsKey)], settings: SettingsStore(fileURL: nil))
        await models.load()
        #expect(!models.canAnswer)
        #expect(models.name(of: ModelRef(backend: .codexCLI, model: "")) == "Codex")
    }
}
