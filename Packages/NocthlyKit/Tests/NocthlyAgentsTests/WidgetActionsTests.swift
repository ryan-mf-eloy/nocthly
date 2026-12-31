import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct WidgetActionsTests {
    private final class MemoryDeeds: WidgetDeedsRepository {
        private let items = MutexBox<[UUID: [WidgetDeed]]>([:])
        func deeds(in conversationID: UUID) async throws -> [WidgetDeed] { items.withLock { $0[conversationID] ?? [] } }
        func save(_ deed: WidgetDeed, in conversationID: UUID) async throws { items.withLock { $0[conversationID, default: []].append(deed) } }
    }

    /// Says yes after having done something else.
    private final class SlowApproval: ApprovalRequesting {
        let meanwhile: @Sendable () async -> Void
        init(_ meanwhile: @escaping @Sendable () async -> Void) { self.meanwhile = meanwhile }
        func decide(_ request: ApprovalRequest) async -> ApprovalDecision {
            await meanwhile()
            return .allowOnce
        }
    }

    private struct Refused: Error {}

    private let github = UUID(), id = UUID()
    private let conversations: MemoryConversations
    private let projects = MemoryProjects()
    private let deeds = MemoryDeeds()
    private let day = Date(timeIntervalSince1970: 1_798_642_800)

    init() { conversations = MemoryConversations([Conversation(id: id, title: "T")]) }

    private func tool(_ name: String, _ access: ToolAccess = .write) -> ToolDescriptor {
        testTool("github_\(name)", access, origin: .connection(id: github, toolName: name), schema: [
            "type": "object", "properties": ["number": ["type": "integer"], "body": ["type": "string"]], "required": ["number"],
        ])
    }

    private func service(_ tools: [ToolDescriptor], policies: [String: ToolPolicy] = [:]) -> ScriptedTools {
        ScriptedTools(tools, configs: [ConnectionConfig(
            id: github, name: "GitHub", catalogID: "github", account: "ana", transport: .stdio(command: "x", arguments: [], environment: [:]), policies: policies
        )])
    }

    private func actions(
        _ service: ScriptedTools, approvals: any ApprovalRequesting = ScriptedApprovals(.deny), read: @escaping WidgetActions.Reading = { _, _ in nil }
    ) -> WidgetActions {
        WidgetActions(
            tools: ToolHub(ScriptedTools([]), connections: service, approvals: approvals), connections: service, conversations: conversations,
            projects: projects, deeds: deeds,
            complete: { action, result in
                var action = action
                action.question = nil
                action.arguments = action.arguments.setting(.string(result.text), at: "body")
                return action
            }, read: read, now: { [day] in day }
        )
    }

    private func action(_ kind: WidgetAction.Kind = .comment, _ tool: String = "comment", input: WidgetAction.Input? = .text(argument: "body", isRequired: true)) -> WidgetAction {
        WidgetAction(kind: kind, connectionID: github, tool: tool, arguments: ["number": 42], input: input, thing: "acme/app#42", name: "acme/app#42")
    }

    @Test func theClickIsTheApprovalOfAWrite() async throws {
        let service = service([tool("comment")]), approvals = ScriptedApprovals(.deny)
        let done = try await actions(service, approvals: approvals).perform(action(), input: "Boa!", in: id)
        #expect(approvals.requests.isEmpty)
        #expect(service.calls.map(\.name) == ["github_comment"])
        #expect(service.calls.first?.arguments == ["number": 42, "body": "Boa!"])
        let deed = try #require(try await deeds.deeds(in: id).first)
        #expect(done == deed)
        #expect(deed.action.arguments == ["number": 42, "body": "Boa!"])
        #expect(deed.said == "Boa!" && deed.date == day)
        #expect(deed.service == "GitHub" && deed.account == "ana")
    }

    @Test(arguments: [("drop", ToolAccess.destructive, ToolPolicy?.none), ("drop", .destructive, .allow), ("comment", .write, .ask)])
    func whatDestroysOrAlwaysAsksIsAskedAboutTheUsualWay(name: String, access: ToolAccess, policy: ToolPolicy?) async throws {
        let service = service([tool(name, access)], policies: policy.map { [name: $0] } ?? [:])
        let no = ScriptedApprovals(.deny)
        await #expect(throws: WidgetActionError.notApproved) { try await actions(service, approvals: no).perform(action(.close, name), input: "x", in: id) }
        #expect(no.requests.first?.call.arguments == ["number": 42, "body": "x"])
        #expect(no.requests.first?.destination == "GitHub")
        #expect(service.calls.isEmpty)
        #expect(try await deeds.deeds(in: id).isEmpty)

        _ = try await actions(service, approvals: ScriptedApprovals(.allowOnce)).perform(action(.close, name), input: "x", in: id)
        #expect(service.calls.count == 1)
    }

    @Test func nothingRunsWithoutItsToolItsSchemaOrPermission() async throws {
        let gone = service([tool("other")])
        await #expect(throws: WidgetActionError.unavailable) { try await actions(gone).perform(action(), input: "x", in: id) }
        let blocked = service([tool("comment")], policies: ["comment": .block])
        await #expect(throws: WidgetActionError.blocked) { try await actions(blocked).perform(action(), input: "x", in: id) }
        let changed = service([tool("comment")])
        let other = WidgetAction(kind: .comment, connectionID: github, tool: "comment", arguments: ["number": "42"])
        await #expect(throws: WidgetActionError.unavailable) { try await actions(changed).perform(other, input: "x", in: id) }
        for service in [gone, blocked, changed] { #expect(service.calls.isEmpty) }
        #expect(try await deeds.deeds(in: id).isEmpty)
    }

    /// Somebody else signed in to the same connection since the card was drawn.
    @Test func aCardDoesNothingWithTheAccountOfSomebodyElse() async throws {
        let service = service([tool("comment")])
        let other = WidgetAction(kind: .comment, connectionID: github, toolKey: "github-2", tool: "comment", arguments: ["number": 42])
        await #expect(throws: WidgetActionError.unavailable) { try await actions(service).perform(other, input: "x", in: id) }
        #expect(service.calls.isEmpty)
    }

    @Test func aProjectLimitsTheActionsOfItsConversations() async throws {
        let project = Project(name: "Aurora", symbol: "globe", colorHex: Project.colors[0], connections: [])
        projects.items.withLock { $0 = [project] }
        try await conversations.save(Conversation(id: id, title: "T", projectID: project.id))
        let service = service([tool("comment"), tool("drop", .destructive)])
        await #expect(throws: WidgetActionError.unavailable) { try await actions(service).perform(action(), input: "x", in: id) }

        projects.items.withLock { [github] in $0[0].connections = [github] }
        _ = try await actions(service).perform(action(), input: "x", in: id)
        #expect(service.calls.count == 1)

        // Taken from the project while its approval waited.
        let slow = SlowApproval { [projects] in projects.items.withLock { $0[0].connections = [] } }
        await #expect(throws: WidgetActionError.unavailable) { try await actions(service, approvals: slow).perform(action(.close, "drop"), input: "x", in: id) }
        #expect(service.calls.count == 1)
    }

    @Test func aQuestionOnlyReads() async throws {
        let service = service([tool("get", .read), tool("comment")])
        var open = action(input: nil)
        open.question = .init(tool: "get", arguments: ["number": 42], subject: .head(argument: "body"))
        let ready = try await actions(service).prepare(open, in: id)
        #expect(ready.question == nil)
        #expect(ready.arguments == ["number": 42, "body": "result of github_get"])
        #expect(try await deeds.deeds(in: id).isEmpty)

        open.question?.tool = "comment"
        let writing = open
        await #expect(throws: WidgetActionError.blocked) { try await actions(service).prepare(writing, in: id) }
        #expect(service.calls.map(\.name) == ["github_get"])
        // Without its answer it does not have everything.
        await #expect(throws: WidgetActionError.unknown) { try await actions(service).perform(writing, input: nil, in: id) }
    }

    @Test func keepsTheThingAsTheServiceShowsItAndOnlyWhatWasDone() async throws {
        let service = service([tool("status")])
        let row = WidgetModel.Row(id: "1", title: "Trava", detail: .issue(.init(state: .done, stateName: "Feito")), thing: "acme/app#42", actions: [action()])
        let widget = WidgetModel(title: "", serviceName: "GitHub", connectionID: github, content: .list([row]))
        let choice = WidgetAction.Input.choice(argument: "body", options: [.init(id: "s1", title: "Feito")])
        let result = try await actions(service, read: { _, _ in widget }).perform(action(.setStatus, "status", input: choice), input: "s1", in: id)
        let deed = try #require(try await deeds.deeds(in: id).first)
        #expect(result == deed)
        #expect(deed.said == "Feito")
        #expect(deed.row?.detail == row.detail && deed.row?.actions == nil)
        #expect(deed.action.input == nil)

        await #expect(throws: Refused.self) {
            try await actions(service, read: { _, _ in throw Refused() }).perform(action(.setStatus, "status", input: choice), input: "s1", in: id)
        }
        #expect(try await deeds.deeds(in: id).count == 1)
        // A place without a conversation has nobody to tell.
        _ = try await actions(service).perform(action(.setStatus, "status", input: choice), input: "s1", in: nil)
        #expect(try await deeds.deeds(in: id).count == 1)
    }
}
