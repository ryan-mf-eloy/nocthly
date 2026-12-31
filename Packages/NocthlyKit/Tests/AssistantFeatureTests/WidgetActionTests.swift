@testable import AssistantFeature
import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import Testing

private let github = UUID()
private let rerunTool = ToolDescriptor(
    name: "github_actions_run_trigger", title: "Run CI", description: "", inputSchema: ["type": "object"], access: .destructive,
    origin: .connection(id: github, toolName: "actions_run_trigger")
)
private let rerun = WidgetAction(
    kind: .rerun, connectionID: github, tool: "actions_run_trigger", arguments: ["run_id": 7], thing: "acme/app#42", name: "acme/app#42"
)
private let place = WidgetDesk.Place(card: "call", connectionID: github, thing: "acme/app#42")

private func connection(isEnabled: Bool = true, policies: [String: ToolPolicy] = [:]) -> ConnectionConfig {
    ConnectionConfig(
        id: github, name: "GitHub", catalogID: "github", transport: .stdio(command: "x", arguments: [], environment: [:]), isEnabled: isEnabled, policies: policies
    )
}

/// Asks like the tool hub does for what destroys.
private final class AskingActing: WidgetActing {
    let approvals: any ApprovalRequesting
    let kept: [WidgetDeed]

    init(_ approvals: any ApprovalRequesting, kept: [WidgetDeed] = []) {
        self.approvals = approvals
        self.kept = kept
    }

    func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed {
        let request = ApprovalRequest(
            tool: rerunTool, call: ToolCall(id: "new", name: rerunTool.name, arguments: action.arguments(with: input)), destination: "GitHub"
        )
        guard await approvals.decide(request) != .deny else { throw WidgetActionError.notApproved }
        return WidgetDeed(date: Date(timeIntervalSince1970: 0), action: action, service: "GitHub")
    }

    func deeds(in conversationID: UUID) async -> [WidgetDeed] { kept }
}

@MainActor
struct WidgetActionTests {
    private let repository = DemoConversations(isEmpty: true)
    private let connections = DemoConnections([ConnectionState(config: connection(), status: .connected(toolCount: 1), tools: [rerunTool])])
    private let services: AppServices
    private let notch = NotchModel()
    private let session: AssistantSession
    private let old = WidgetDeed(date: Date(timeIntervalSince1970: 0), action: rerun, service: "GitHub")

    init() {
        var services = AppServices.demo(isEmpty: true)
        services.assistant = ScriptedAssistant(repository)
        services.conversations = repository
        services.connections = connections
        services.widgetActions = AskingActing(services.approvals, kept: [old])
        self.services = services
        session = AssistantSession(services: services, notch: notch, settings: SettingsStore(fileURL: nil), widget: { [connections] _, tool, _ in
            guard let tool, let live = connections.currentStates().first(where: { !$0.usableTools.isEmpty }) else { return nil }
            return WidgetModel(title: tool.title, serviceName: "GitHub", account: live.config.account, content: .document(markdown: ""))
        }, now: { Date() })
        notch.send(.open(.assistant(conversation: nil)))
        session.start()
        session.show(nil)
    }

    private func wait(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    private func stored(in project: UUID? = nil) async throws -> (AssistantThread, WidgetDesk) {
        let id = UUID()
        repository.save(Conversation(id: id, title: "Chart", projectID: project))
        repository.save(.user("How is it?"), in: id)
        let thread = session.thread(for: id)
        await thread.load()
        return (thread, try #require(thread.widgets))
    }

    @Test func whatIsOfferedFollowsTheConnection() async throws {
        let (_, desk) = try await stored()
        await wait { desk.allows(rerun) }
        connections.save(connection(policies: ["actions_run_trigger": .block]), secret: nil)
        await wait { !desk.allows(rerun) }
        connections.save(connection(), secret: nil)
        await wait { desk.allows(rerun) }
        connections.save(connection(isEnabled: false), secret: nil)
        await wait { !desk.allows(rerun) }
        connections.save(connection(), secret: nil)
        await wait { desk.allows(rerun) }
        connections.disconnect(id: github)
        await wait { !desk.allows(rerun) }
        connections.remove(id: github)
        connections.save(connection(), secret: nil)
        // It is back without its tools.
        #expect(!desk.allows(rerun))
    }

    @Test func aResultIsDrawnWhenItsConnectionComesBack() async throws {
        connections.disconnect(id: github)
        let id = UUID(), call = ToolCall(id: "call", name: rerunTool.name, arguments: [:])
        repository.save(Conversation(id: id, title: "Chart"))
        repository.save(.user("How is it?"), in: id)
        repository.save(ChatMessage(role: .assistant, parts: [.toolCall(call)]), in: id)
        repository.save(ChatMessage(role: .tool, parts: [.toolResult(.text("7", callID: call.id))]), in: id)
        repository.save(.user("And now?"), in: id)
        let thread = session.thread(for: id)
        await thread.load()
        #expect(thread.turns.first?.tools.first?.state == .done)
        #expect(thread.turns.first?.tools.first?.widget == nil)

        connections.connect(id: github)
        await wait { thread.turns.first?.tools.first?.widget?.title == "Run CI" }
        #expect(thread.turns.count == 2)
        // The card tells whose account it is, so it follows a new sign-in.
        var other = connection()
        other.account = "rui"
        connections.save(other, secret: nil)
        await wait { thread.turns.first?.tools.first?.widget?.account == "rui" }
        // Going away takes nothing from the screen.
        connections.disconnect(id: github)
        await wait { thread.widgets?.allows(rerun) == false }
        #expect(thread.turns.first?.tools.first?.widget?.title == "Run CI")
    }

    /// The results of a step are saved together at its end, which may be long after a widget was there to be used.
    @Test func whatWasDoneWhileTheAnswerWentOnStillCounts() async throws {
        let id = UUID(), call = ToolCall(id: "call", name: rerunTool.name, arguments: [:]), start = Date(timeIntervalSince1970: 1000)
        repository.save(Conversation(id: id, title: "Chart"))
        repository.save(ChatMessage(role: .assistant, parts: [.toolCall(call)], createdAt: start), in: id)
        repository.save(ChatMessage(role: .tool, parts: [.toolResult(.text("7", callID: call.id))], createdAt: start.addingTimeInterval(120)), in: id)
        let thread = session.thread(for: id)
        await thread.load()
        let date = try #require(thread.turns.first?.tools.first?.finishedAt)
        #expect(WidgetDeed(date: start.addingTimeInterval(30), action: rerun, service: "GitHub").isAfter(date))
    }

    @Test func theProjectOfTheConversationLimitsIt() async throws {
        let without = Project(name: "Without", connections: []), with = Project(name: "With", connections: [github])
        try await services.projects.save(without)
        try await services.projects.save(with)
        await services.projectDesk.reload()
        let (_, free) = try await stored(), (_, closed) = try await stored(in: without.id), (_, open) = try await stored(in: with.id)
        await wait { free.allows(rerun) }
        #expect(open.allows(rerun))
        #expect(!closed.allows(rerun))
        let (_, lost) = try await stored(in: UUID())
        #expect(!lost.allows(rerun))
    }

    @Test func whatWasDoneComesBackWithTheConversation() async throws {
        let (thread, desk) = try await stored()
        #expect(desk.deeds == [old])
        #expect(thread.phase == .ready)
    }

    @Test func anApprovalBelongsToTheCardThatAsked() async throws {
        let (thread, desk) = try await stored()
        desk.open(rerun, at: place, title: "Chart", serviceID: "github")
        desk.confirm(place)
        await wait { session.approvals.count == 1 }
        let request = try #require(session.approvals.first), draft = try #require(thread.widgetAction(waitingFor: request))
        #expect(session.thread(waitingFor: request) === thread)
        #expect(session.approvals(for: thread.id).map(\.id) == [request.id])
        #expect(desk.isWaiting(draft))
        #expect(draft.sentence == L("Rodar de novo o que falhou em acme/app#42", "Run again what failed in acme/app#42"))

        session.answer(request, .deny)
        await wait { session.approvals.isEmpty }
        await wait { desk.draft(sending: ["run_id": 7], to: "actions_run_trigger", of: github) == nil }
        #expect(desk.isBusy && desk.deeds == [old])
        #expect(!desk.isWaiting(draft))

        desk.confirm(place)
        await wait { session.approvals.count == 1 }
        session.answer(try #require(session.approvals.first), .allowOnce)
        await wait { !desk.isBusy }
        #expect(desk.deeds.count == 2)
    }

    @Test func theNoticeSaysWhatThePersonIsDoing() async throws {
        let (thread, desk) = try await stored()
        session.hide()
        desk.open(rerun, at: place, title: "Chart", serviceID: "github")
        desk.confirm(place)
        await wait { !notch.state.peeks.isEmpty }
        let peek = try #require(notch.state.peeks.first)
        #expect(peek.title == L("Rodar de novo o que falhou em acme/app#42?", "Run again what failed in acme/app#42?"))
        #expect(peek.route == .assistant(conversation: thread.id))
        session.answer(try #require(session.approvals.first), .deny)
        await wait { notch.state.peeks.isEmpty }
    }

    @Test func aConversationWithSomethingOpenIsKept() async throws {
        let (thread, desk) = try await stored()
        desk.open(rerun, at: place, title: "Chart", serviceID: "github")
        for _ in 0..<20 { _ = try await stored() }
        #expect(session.thread(for: thread.id) === thread)
    }
}
