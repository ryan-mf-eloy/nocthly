import Foundation
import NocthlyCore

/// Where a tool call comes from, which decides what it may do.
public struct ToolScope: Hashable, Sendable {
    /// Lets an approval given "once per conversation" be remembered. Without it, such tools ask every time.
    public var conversationID: UUID?
    /// Leaves out every tool that changes something, for answers written while a meeting runs.
    public var isReadOnly: Bool
    /// `nil` reaches everything. Otherwise what is outside the project does not exist for the assistant.
    public var project: ToolProject?
    /// All the model has seen in the conversation was written by the person. Only then may it keep a memory without asking.
    public var hasOnlyTheirWords: Bool

    public init(conversationID: UUID? = nil, isReadOnly: Bool = false, project: ToolProject? = nil, hasOnlyTheirWords: Bool = false) {
        self.conversationID = conversationID
        self.isReadOnly = isReadOnly
        self.project = project
        self.hasOnlyTheirWords = hasOnlyTheirWords
    }
}

/// What a project lets the assistant reach.
public struct ToolProject: Hashable, Sendable {
    public var id: UUID
    /// The connections it may use. `nil` is all of them.
    public var connections: Set<UUID>?

    public init(id: UUID, connections: Set<UUID>? = nil) {
        self.id = id
        self.connections = connections
    }

    public init(_ project: Project) { self.init(id: project.id, connections: project.connections.map(Set.init)) }

    /// For a caller nobody can place: a project with nothing in it.
    static var nothing: ToolProject { ToolProject(id: UUID(), connections: []) }

    func allows(_ tool: ToolDescriptor) -> Bool {
        guard case .connection(let id, _) = tool.origin, let connections else { return true }
        return connections.contains(id)
    }
}

/// The app's own tools. They get the scope with each call, because they are the ones that keep it.
public protocol NativeToolProvider: Sendable {
    func tools() async -> [ToolDescriptor]
    func call(_ call: ToolCall, in scope: ToolScope) async throws -> ToolResult
}

/// Every tool the assistant can use, and the only way to run one: policy, approval, execution, size limit.
///
/// `AgentRuntime` runs tools with `run(_:in:)`. The bridge that serves command-line agents uses the hub as a plain
/// `ToolProvider`. Both paths go through the same checks.
public final class ToolHub: ToolProvider {
    /// Longest tool result sent to a model, in characters.
    public static let resultLimit = 40_000

    /// The turn a command-line agent works for. Set while its program starts, kept by `BridgeListener` with the
    /// token that program gets, and set again around everything that arrives with that token.
    @TaskLocal static var servedTurn: UUID?

    private let native: any NativeToolProvider
    private let connections: (any ConnectionManaging)?
    private let approvals: any ApprovalRequesting
    private let settings: @Sendable () -> AppSettings
    private let alwaysAllow: @Sendable (ToolDescriptor) async -> Void

    private struct Grant: Hashable { var conversationID: UUID, tool: String }
    /// Asked right before a tool runs, since an answer and an approval take time and the project can change meanwhile.
    typealias Check = @Sendable (ToolDescriptor) async -> Bool
    private struct Turn {
        var scope: ToolScope
        var stillAllows: Check
        var served: [(call: ToolCall, result: ToolResult)] = []
    }
    private let grants = MutexBox<Set<Grant>>([])
    private let serving = MutexBox<[UUID: Turn]>([:])

    /// - Parameters:
    ///   - connections: the connected services, if any.
    ///   - alwaysAllow: saves the person's "always allow" for one of the app's own tools. It must be visible in
    ///     `settings` when it returns. A connection keeps the choices about its own tools.
    public init(
        native: any NativeToolProvider, connections: (any ConnectionManaging)? = nil, approvals: any ApprovalRequesting,
        settings: @escaping @Sendable () -> AppSettings, alwaysAllow: @escaping @Sendable (ToolDescriptor) async -> Void
    ) {
        self.native = native
        self.connections = connections
        self.approvals = approvals
        self.settings = settings
        self.alwaysAllow = alwaysAllow
    }

    /// Reads and saves "always allow" in the app's settings.
    public convenience init(
        native: any NativeToolProvider, connections: (any ConnectionManaging)? = nil, approvals: any ApprovalRequesting,
        store: SettingsStore
    ) {
        self.init(native: native, connections: connections, approvals: approvals, settings: store.reader) { tool in
            await MainActor.run {
                // It has a setting of its own, where the person finds it again.
                if MemoryRules.tools.contains(tool.name) { return store.settings.assistant.memory = .automatic }
                guard !store.settings.ai.alwaysAllowedTools.contains(tool.name) else { return }
                store.settings.ai.alwaysAllowedTools.append(tool.name)
            }
        }
    }

    // MARK: Offering

    public func tools() async -> [ToolDescriptor] {
        guard let turn = bridgeTurn else { return [] }
        return await tools(in: turn.scope)
    }

    /// What a model is offered: every allowed tool, or the native ones plus a search when there are more than 40.
    public func tools(in scope: ToolScope) async -> [ToolDescriptor] {
        let catalog = await catalog(for: scope)
        func isOffered(_ tool: ToolDescriptor) -> Bool {
            if case .refuse = verdict(on: tool, in: catalog, scope: scope) { false } else { true }
        }
        return ToolSearch.offered(native: catalog.native.filter(isOffered), connected: catalog.connected.filter(isOffered), services: catalog.names)
    }

    // MARK: Running

    /// For the bridge, within the scope of the turn the command-line agent is running. The result is marked as
    /// untrusted text, since it goes straight to a model.
    public func call(_ call: ToolCall) async throws -> ToolResult {
        guard let turn = bridgeTurn else { return .text("Cancelled.", callID: call.id, isError: true) }
        let result = await run(call, in: turn.scope, while: turn.stillAllows)
        if let id = Self.servedTurn {
            serving.withLock { turns in
                guard let served = turns[id]?.served else { return }
                turns[id]?.served = served.suffix(31) + [(call, result)]
                if !MemoryRules.tools.contains(Self.target(of: call).name) { turns[id]?.scope.hasOnlyTheirWords = false }
            }
        }
        let name = Self.target(of: call).name
        var marked = SkillTool.isTrusted(result, of: name) ? result : UntrustedText.wrap(result, source: name)
        // The agents hand this to the model in place of the text, without its markers and its size limit.
        marked.structured = nil
        marked.meta = nil
        return marked
    }

    /// Runs a call from a model. Problems the model can react to, a denial included, come back as error results.
    public func run(_ call: ToolCall, in scope: ToolScope) async -> ToolResult {
        await run(call, in: scope, while: { _ in true })
    }

    func run(_ call: ToolCall, in scope: ToolScope, while stillAllows: Check) async -> ToolResult {
        let catalog = await catalog(for: scope)
        if call.name == ToolSearch.findName {
            if let problem = ToolArguments.problem(in: call.arguments, schema: ToolSearch.find.inputSchema) {
                return .text(problem, callID: call.id, isError: true)
            }
            let allowed = catalog.connected.filter {
                if case .refuse = verdict(on: $0, in: catalog, scope: scope) { false } else { true }
            }
            return limited(ToolSearch.answer(to: call, tools: allowed, services: catalog.names))
        }
        guard let (tool, inner) = resolve(call, in: catalog) else {
            return .text("There is no tool named \"\(Self.target(of: call).name)\".", callID: call.id, isError: true)
        }
        if let problem = ToolArguments.problem(in: inner.arguments, schema: tool.inputSchema) {
            return .text(problem, callID: call.id, isError: true)
        }
        switch verdict(on: tool, for: inner, in: catalog, scope: scope) {
        case .refuse(let reason):
            return .interrupted(.notAllowed, reason, callID: call.id)
        case .ask:
            guard await isApproved(tool, inner, in: catalog, scope: scope) else {
                if Task.isCancelled { return .interrupted(.cancelled, "Cancelled.", callID: call.id) }
                return .interrupted(
                    .notAllowed, "The person did not allow this action. Do not try it again unless they ask.", callID: call.id
                )
            }
        case .run:
            break
        }
        return await execute(inner, tool, in: scope, while: stillAllows)
    }

    /// Runs what the person confirmed on a widget. Their click is the approval of a tool that writes; one that destroys, or that
    /// they want to be asked about, still asks. In a scope that is read-only it may be called without them having confirmed.
    /// - Parameter toolName: the server's own name for the tool.
    /// - Throws: `WidgetActionError` when nothing ran. A service that said no answers with an error result.
    func perform(
        _ toolName: String, of connectionID: UUID, with arguments: JSONValue, in scope: ToolScope, while stillAllows: Check
    ) async throws -> ToolResult {
        let catalog = await catalog(for: scope)
        let origin = ToolOrigin.connection(id: connectionID, toolName: toolName)
        guard let tool = catalog.connected.first(where: { $0.origin == origin }) else { throw WidgetActionError.unavailable }
        let call = ToolCall(id: UUID().uuidString, name: tool.name, arguments: arguments)
        // The server changed what it takes since the widget was drawn.
        guard ToolArguments.problem(in: arguments, schema: tool.inputSchema) == nil else { throw WidgetActionError.unavailable }
        switch verdict(on: tool, in: catalog, scope: scope) {
        case .refuse: throw WidgetActionError.blocked
        case .ask where tool.access == .destructive || catalog.services[connectionID]?.policies[toolName] == .ask:
            guard await isApproved(tool, call, in: catalog, scope: scope) else {
                try Task.checkCancellation()
                throw WidgetActionError.notApproved
            }
        case .ask, .run: break
        }
        guard await stillAllows(tool) else { throw WidgetActionError.unavailable }
        try Task.checkCancellation()
        return try await carryOut(call, tool, in: scope)
    }

    /// The tool a call reaches and the call it receives, seeing through `use_tool`. `nil` when there is none.
    public func resolve(_ call: ToolCall) async -> (tool: ToolDescriptor, call: ToolCall)? {
        if call.name == ToolSearch.findName { return (ToolSearch.find, call) }
        return resolve(call, in: await catalog())
    }

    /// Whether the call only reads and asks nothing, so it can run next to others.
    func runsUnattended(_ call: ToolCall, in scope: ToolScope) async -> Bool {
        if call.name == ToolSearch.findName { return true }
        let catalog = await catalog(for: scope)
        guard let (tool, inner) = resolve(call, in: catalog) else { return true }
        if case .ask = verdict(on: tool, for: inner, in: catalog, scope: scope) { return false }
        return tool.access == .read
    }

    /// Tells the hub which turn the bridge's calls belong to, until `endServing`.
    func beginServing(_ scope: ToolScope, while stillAllows: @escaping Check = { _ in true }) -> UUID {
        let token = UUID()
        serving.withLock { $0[token] = Turn(scope: scope, stillAllows: stillAllows) }
        return token
    }

    func endServing(_ token: UUID) { serving.withLock { $0[token] = nil } }

    /// The rules of the turn a call comes from. `nil` when that turn is over: its program can live a little longer,
    /// and nothing it still asks for may run. A caller without a turn gets the strictest rules in force.
    private var bridgeTurn: Turn? {
        serving.withLock { turns in
            if let turn = Self.servedTurn { return turns[turn] }
            let scopes = turns.values.map(\.scope), checks = turns.values.map(\.stillAllows)
            let projects = Set(scopes.compactMap(\.project))
            return Turn(scope: ToolScope(isReadOnly: scopes.contains(where: \.isReadOnly), project: projects.count > 1 ? .nothing : projects.first)) { tool in
                for check in checks where await !check(tool) { return false }
                return true
            }
        }
    }

    /// The full result of a call the bridge served in this turn, for a backend that only reports the text it passed on.
    func servedResult(for call: ToolCall, in turn: UUID) -> ToolResult? {
        serving.withLock { $0[turn]?.served.last { $0.call.name == call.name && $0.call.arguments == call.arguments }?.result }
    }

    // MARK: Rules

    private enum Verdict { case run, ask, refuse(String) }

    /// - Parameter call: `nil` while the tool is only being offered.
    private func verdict(on tool: ToolDescriptor, for call: ToolCall? = nil, in catalog: Catalog, scope: ToolScope) -> Verdict {
        if tool.origin == .native, MemoryRules.tools.contains(tool.name) {
            if scope.isReadOnly { return .refuse("Only tools that read can be used here.") }
            return switch settings().assistant.memory {
            case .off: .refuse("The person turned memory off.")
            case .asks: .ask
            case .automatic: call.map { MemoryRules.runsAlone($0, in: scope) } ?? true ? .run : .ask
            }
        }
        let policy: ToolPolicy? = switch tool.origin {
        case .native: settings().ai.alwaysAllowedTools.contains(tool.name) ? .allow : nil
        case .connection(let id, let toolName): catalog.services[id]?.policies[toolName]
        }
        if policy == .block { return .refuse("The person blocked this tool.") }
        if scope.isReadOnly, tool.access != .read { return .refuse("Only tools that read can be used here.") }
        let asksOnce = tool.origin == .native && NativeTools.askingOncePerConversation.contains(tool.name)
        // Nobody asked for this answer: words said in a call must not be enough to use what the person decides about.
        if scope.isReadOnly, asksOnce { return .refuse("This tool can only be used when the person asks for it.") }
        if tool.access == .destructive { return .ask }
        if policy == .allow { return .run }
        if policy == .ask || tool.access == .write { return .ask }
        guard asksOnce else { return .run }
        guard let id = scope.conversationID else { return .ask }
        return grants.withLock { $0.contains(Grant(conversationID: id, tool: tool.name)) } ? .run : .ask
    }

    private func isApproved(_ tool: ToolDescriptor, _ call: ToolCall, in catalog: Catalog, scope: ToolScope) async -> Bool {
        var request = ApprovalRequest(tool: tool, call: call, destination: destination(of: tool, in: catalog))
        if case .connection(let id, _) = tool.origin { request.account = catalog.accounts.label(of: id) }
        let decision = await approvals.decide(request)
        guard !Task.isCancelled else { return false }
        switch decision {
        case .deny:
            return false
        case .allowAlways where tool.access != .destructive:
            if case .connection(let id, let toolName) = tool.origin {
                // Not saved: it runs this time and asks again the next one.
                try? await connections?.setPolicy(.allow, for: toolName, of: id)
            } else {
                await alwaysAllow(tool)
            }
        case .allowOnce, .allowAlways:
            break
        }
        if let id = scope.conversationID, tool.origin == .native, NativeTools.askingOncePerConversation.contains(tool.name) {
            grants.withLock { _ = $0.insert(Grant(conversationID: id, tool: tool.name)) }
        }
        return true
    }

    private func destination(of tool: ToolDescriptor, in catalog: Catalog) -> String {
        switch tool.origin {
        case .native: NativeTools.destination(of: tool.name)
        case .connection(let id, _): catalog.services[id].map(catalog.accounts.service) ?? L("Conexão", "Connection")
        }
    }

    // MARK: Execution

    private func execute(_ call: ToolCall, _ tool: ToolDescriptor, in scope: ToolScope, while stillAllows: Check) async -> ToolResult {
        do {
            try Task.checkCancellation()
            guard await stillAllows(tool) else {
                try Task.checkCancellation()
                return .text(
                    "The project of this conversation changed, so this can no longer be used. Answer with what you already have, and say that the next question will use the project as it is now.",
                    callID: call.id, isError: true
                )
            }
            return try await carryOut(call, tool, in: scope)
        } catch is CancellationError {
            return .interrupted(.cancelled, "Cancelled.", callID: call.id)
        } catch {
            return .text("The tool failed: \(error.localizedDescription)", callID: call.id, isError: true)
        }
    }

    private func carryOut(_ call: ToolCall, _ tool: ToolDescriptor, in scope: ToolScope) async throws -> ToolResult {
        var result = if tool.origin != .native, let connections {
            try await connections.call(call)
        } else {
            try await native.call(call, in: scope)
        }
        result.callID = call.id
        return limited(result)
    }

    private func limited(_ result: ToolResult) -> ToolResult {
        var result = result
        if result.content.isEmpty, let structured = result.structured { result.content = [.text(structured.jsonString)] }
        var left = Self.resultLimit
        result.content = result.content.compactMap { item in
            guard case .text(let text) = item else { return item }
            guard left > 0 else { return nil }
            defer { left -= text.count }
            guard text.count > left else { return item }
            return .text(text.prefix(left) + "\n[Cut: the result had \(text.count) characters. Ask for something more specific to see the rest.]")
        }
        return result
    }

    // MARK: Catalog

    private struct Catalog {
        var native: [ToolDescriptor]
        var connected: [ToolDescriptor]
        var services: [UUID: ConnectionConfig]
        /// Of all the connections, also outside a project: the person knows them by these names everywhere.
        var accounts = ServiceAccounts()
        var known: [CatalogEntry] = []

        /// For the model, which only hears of the accounts it can reach.
        var names: [UUID: ToolSearch.Service] {
            let accounts = ServiceAccounts(Array(services.values), catalog: known)
            return services.mapValues { ToolSearch.Service(name: accounts.service(of: $0), account: accounts.description(of: $0.id)) }
        }
    }

    /// The tools of a scope. One that its project leaves out is as if it did not exist, also for whoever knows its name.
    private func catalog(for scope: ToolScope) async -> Catalog {
        var catalog = await catalog()
        guard let project = scope.project else { return catalog }
        catalog.connected.removeAll { !project.allows($0) }
        if let connections = project.connections { catalog.services = catalog.services.filter { connections.contains($0.key) } }
        return catalog
    }

    private func catalog() async -> Catalog {
        let own = await native.tools()
        guard let connections else { return Catalog(native: own, connected: [], services: [:]) }
        // A server cannot take the name of one of Nocthly's own tools.
        let taken = Set(own.map(\.name) + [ToolSearch.findName, ToolSearch.useName])
        let configs = await connections.currentStates().map(\.config)
        let services = Dictionary(configs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let connected = await connections.tools()
            .filter { !taken.contains($0.name) && $0.origin != .native }
            .sorted { $0.name < $1.name }
        let known = connections.catalog()
        return Catalog(
            native: own, connected: connected, services: services, accounts: ServiceAccounts(configs, catalog: known), known: known
        )
    }

    private static func target(of call: ToolCall) -> ToolCall {
        guard call.name == ToolSearch.useName else { return call }
        return ToolCall(id: call.id, name: call.arguments["name"]?.stringValue ?? "", arguments: call.arguments["arguments"] ?? [:])
    }

    private func resolve(_ call: ToolCall, in catalog: Catalog) -> (tool: ToolDescriptor, call: ToolCall)? {
        let target = Self.target(of: call)
        return (catalog.native + catalog.connected).first { $0.name == target.name }.map { ($0, target) }
    }
}
