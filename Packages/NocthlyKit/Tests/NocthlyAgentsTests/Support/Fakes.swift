import Foundation
import NocthlyCore
@testable import NocthlyAgents

final class MemoryConversations: ConversationsRepository {
    private let items: MutexBox<[UUID: Conversation]>
    private let stored = MutexBox<[UUID: [ChatMessage]]>([:])

    init(_ conversations: [Conversation] = []) {
        items = MutexBox(Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) }))
    }

    /// Behaves like a database: refuses work from a cancelled task.
    private func check() throws { try Task.checkCancellation() }

    func conversations(in projectID: UUID?, limit: Int) async throws -> [Conversation] { Array(items.withLock { Array($0.values) }.prefix(limit)) }
    func conversation(id: UUID) async throws -> Conversation? { items.withLock { $0[id] } }
    func save(_ conversation: Conversation) async throws { try check(); items.withLock { $0[conversation.id] = conversation } }
    func delete(id: UUID) async throws { items.withLock { $0[id] = nil } }
    func messages(in conversationID: UUID) async throws -> [ChatMessage] { stored.withLock { $0[conversationID] ?? [] } }
    func save(_ message: ChatMessage, in conversationID: UUID) async throws {
        try check()
        stored.withLock { all in
            var list = all[conversationID] ?? []
            if let index = list.firstIndex(where: { $0.id == message.id }) { list[index] = message } else { list.append(message) }
            all[conversationID] = list
        }
    }
    func rewind(_ conversationID: UUID, before messageID: UUID) async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

final class MemoryProjects: ProjectsRepository {
    let items = MutexBox<[Project]>([])
    func projects() async throws -> [Project] { items.withLock { $0 } }
    func project(id: UUID) async throws -> Project? { items.withLock { $0.first { $0.id == id } } }
    func save(_ project: Project) async throws {}
    func delete(id: UUID) async throws {}
    func items(in projectID: UUID, limit: Int) async throws -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// Plays prepared answers in order and records the requests.
final class ScriptedBackend: AgentBackend {
    enum Step: Sendable { case event(AgentEvent), fail(AgentError), wait, run(@Sendable () async -> Void) }

    let id: BackendID
    let runsToolLoop: Bool
    private let state: MutexBox<BackendAvailability>
    private let answers: MutexBox<[[Step]]>
    private let received = MutexBox<[AgentRequest]>([])
    private let checks = MutexBox(0)

    init(_ id: BackendID = .anthropicAPI, runsToolLoop: Bool = false, state: BackendAvailability = .ready(detail: nil), _ answers: [Step]...) {
        self.id = id
        self.runsToolLoop = runsToolLoop
        self.state = MutexBox(state)
        self.answers = MutexBox(answers)
    }

    var requests: [AgentRequest] { received.withLock { $0 } }
    var availabilityChecks: Int { checks.withLock { $0 } }

    func availability() async -> BackendAvailability {
        checks.withLock { $0 += 1 }
        return state.withLock { $0 }
    }
    func models() async throws -> [ModelInfo] { [] }

    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        received.withLock { $0.append(request) }
        let steps = answers.withLock { $0.isEmpty ? [.event(.textDelta("ok")), .event(.completed(.endTurn))] : $0.removeFirst() }
        return AsyncThrowingStream { continuation in
            let task = Task {
                for step in steps {
                    switch step {
                    case .event(let event): continuation.yield(event)
                    case .fail(let error): continuation.finish(throwing: error)
                    case .wait: try? await Task.sleep(for: .seconds(60))
                    case .run(let work): await work()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension ScriptedBackend.Step {
    static func text(_ text: String) -> Self { .event(.textDelta(text)) }
    static func call(_ id: String, _ name: String, _ arguments: JSONValue = [:]) -> Self {
        .event(.toolCall(ToolCall(id: id, name: name, arguments: arguments)))
    }
    static func done(_ reason: StopReason = .endTurn) -> Self { .event(.completed(reason)) }
}

/// Answers every approval the same way and records what was asked.
final class ScriptedApprovals: ApprovalRequesting {
    private let decision: ApprovalDecision
    private let asked = MutexBox<[ApprovalRequest]>([])
    init(_ decision: ApprovalDecision = .allowOnce) { self.decision = decision }
    var requests: [ApprovalRequest] { asked.withLock { $0 } }
    func decide(_ request: ApprovalRequest) async -> ApprovalDecision {
        asked.withLock { $0.append(request) }
        return decision
    }
}

/// Tools that record their calls. Shared by the native and the connected fakes.
final class ScriptedTools: ConnectionManaging, NativeToolProvider {
    typealias Handler = @Sendable (ToolCall) async throws -> ToolResult
    private let list: [ToolDescriptor]
    private let entries: [CatalogEntry]
    private let configs: MutexBox<[ConnectionConfig]>
    private let handler: Handler
    private let called = MutexBox<[ToolCall]>([])
    private let scoped = MutexBox<[ToolScope]>([])

    init(_ list: [ToolDescriptor], configs: [ConnectionConfig] = [], entries: [CatalogEntry] = [], handler: @escaping Handler = { .text("result of \($0.name)", callID: $0.id) }) {
        self.list = list
        self.entries = entries
        self.configs = MutexBox(configs)
        self.handler = handler
    }

    var calls: [ToolCall] { called.withLock { $0 } }
    /// Of the calls that arrived as the app's own.
    var scopes: [ToolScope] { scoped.withLock { $0 } }
    func catalog() -> [CatalogEntry] { entries }
    func tools() async -> [ToolDescriptor] { list }
    func call(_ call: ToolCall) async throws -> ToolResult {
        called.withLock { $0.append(call) }
        return try await handler(call)
    }
    func call(_ call: ToolCall, in scope: ToolScope) async throws -> ToolResult {
        scoped.withLock { $0.append(scope) }
        return try await self.call(call)
    }
    func currentStates() async -> [ConnectionState] {
        configs.withLock { $0 }.map { ConnectionState(config: $0, status: .connected(toolCount: list.count), tools: list) }
    }
    func states() -> AsyncStream<[ConnectionState]> { AsyncStream { _ in } }
    func save(_ config: ConnectionConfig, secret: String?) async throws {
        configs.withLock { configs in configs = configs.map { $0.id == config.id ? config : $0 } }
    }
    func remove(id: UUID) async throws {}
    func connect(id: UUID) async {}
    func disconnect(id: UUID) async {}
    func appResource(uri: String, connectionID: UUID) async throws -> AppResource { AppResource(html: "") }
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) async throws -> ToolResult { .text("", callID: "") }
}

final class SettingsBox: Sendable {
    private let box = MutexBox(AppSettings())
    init(_ change: (inout AppSettings) -> Void = { _ in }) { edit(change) }
    var reader: @Sendable () -> AppSettings { { [box] in box.withLock { $0 } } }
    func edit(_ change: (inout AppSettings) -> Void) { box.withLock { change(&$0) } }
}

extension ToolHub {
    convenience init(
        _ native: ScriptedTools, connections: ScriptedTools? = nil, approvals: any ApprovalRequesting = ScriptedApprovals(),
        settings: SettingsBox = SettingsBox()
    ) {
        self.init(native: native, connections: connections, approvals: approvals, settings: settings.reader) { tool in
            settings.edit { $0.ai.alwaysAllowedTools.append(tool.name) }
        }
    }
}

/// Waits for something that happens on another task, checking every few milliseconds.
func eventually(_ condition: () async throws -> Bool) async throws -> Bool {
    for _ in 0..<5_000 {
        if try await condition() { return true }
        try await Task.sleep(for: .milliseconds(5))
    }
    return false
}
