import Foundation
import NocthlyCore

/// ChatGPT through the user's own Codex, unmodified and signed in by the user in the terminal.
///
/// Each turn starts `codex app-server`, continues the saved thread, runs one turn and lets the program end. Its
/// commands, file changes and other built-in tools are switched off, and refused if it asks anyway.
public struct CodexBackend: AgentBackend {
    public let id = BackendID.codexCLI
    public let runsToolLoop = true

    public static let executableName = "codex"
    public static let loginCommand = "codex login"
    public static let installHint = "https://developers.openai.com/codex/cli"

    private let runtime: CLIRuntime
    private let bridge: BridgeCommandProvider?
    private let startTimeout: Duration
    /// What Codex last said about its models, by id.
    private let listed = MutexBox<[String: ListedModel]>([:])

    /// - Parameter bridge: gives the command of the tool server for each turn. Nil runs without tools.
    public init(runtime: CLIRuntime, bridge: BridgeCommandProvider?) {
        self.init(runtime: runtime, bridge: bridge, startTimeout: .seconds(30))
    }

    /// The same bridge command for every turn.
    public init(runtime: CLIRuntime, bridge: BridgeCommand) {
        self.init(runtime: runtime) { _ in bridge }
    }

    init(runtime: CLIRuntime, bridge: BridgeCommandProvider?, startTimeout: Duration) {
        self.runtime = runtime
        self.bridge = bridge
        self.startTimeout = startTimeout
    }

    // MARK: - State of the app

    public func availability() async -> BackendAvailability {
        guard let executable = await runtime.locator.locate(Self.executableName) else {
            return .notInstalled(installHint: Self.installHint)
        }
        do {
            return try await withServer(executable) { peer in
                let account = try await readAccount(peer)
                guard account.isUsable else { return .needsLogin(command: Self.loginCommand) }
                return .ready(detail: account.plan)
            }
        } catch {
            return .unavailable(reason: Self.reason(error))
        }
    }

    private struct ListedModel: Sendable {
        var info: ModelInfo
        var isDefault: Bool
    }

    /// The account's models. When Codex cannot list them, only the account's default is left.
    public func models() async throws -> [ModelInfo] {
        let executable = try await locate()
        return try await withServer(executable) { peer in
            let settings = await configuration(peer)
            let models = (try? await listModels(peer, timeout: startTimeout)) ?? []
            var standard = ModelInfo(
                ref: ModelRef(backend: id, model: ""), name: L("Padrão da sua conta", "Your account's default")
            )
            let own = settings["model"]?.stringValue
            if let model = models.first(where: { own == nil ? $0.isDefault : $0.info.ref.model == own })?.info {
                standard.detail = model.name
                standard.supportsImages = model.supportsImages
                standard.efforts = model.efforts
                standard.defaultEffort = Self.automaticEffort(model, settings)
            }
            return [standard] + ModelCatalog.openAI.arranged(models.map { model in
                var info = model.info
                info.defaultEffort = Self.automaticEffort(info, settings)
                return (info.ref.model, info)
            })
        }
    }

    private func listModels(_ peer: CLIRPCPeer, timeout: Duration) async throws -> [ListedModel] {
        var models: [ListedModel] = []
        var cursor = JSONValue.null
        repeat {
            let page = try await peer.call("model/list", ["cursor": cursor, "includeHidden": false], timeout: timeout)
            models += (page["data"]?.arrayValue ?? []).compactMap(Self.model)
            cursor = page["nextCursor"] ?? .null
        } while !cursor.isNull && models.count < 200
        listed.withLock { $0 = Dictionary(models.map { ($0.info.ref.model, $0) }, uniquingKeysWith: { first, _ in first }) }
        return models
    }

    private static func model(_ item: JSONValue) -> ListedModel? {
        guard item["hidden"]?.boolValue != true, let id = item["model"]?.stringValue ?? item["id"]?.stringValue else { return nil }
        // Not the API's levels and defaults: Codex has its own.
        let known = ModelCatalog.openAI[id]
        let levels = (item["supportedReasoningEfforts"]?.arrayValue ?? []).compactMap { $0["reasoningEffort"]?.stringValue }
        return ListedModel(
            info: ModelInfo(
                ref: ModelRef(backend: .codexCLI, model: id), name: known?.name ?? item["displayName"]?.stringValue ?? id,
                detail: known?.strength?.text,
                supportsImages: item["inputModalities"]?.arrayValue?.contains("image") ?? true,
                efforts: ReasoningEffort.known.filter { levels.contains($0.rawValue) },
                defaultEffort: item["defaultReasoningEffort"]?.stringValue.map(ReasoningEffort.init), isPrevious: known?.isPrevious ?? false
            ),
            isDefault: item["isDefault"]?.boolValue == true
        )
    }

    private struct Account: Sendable {
        var isUsable: Bool
        var plan: String?
    }

    /// Only whether there is an account and its plan. `refreshToken: false` keeps this off the network.
    private func readAccount(_ peer: CLIRPCPeer) async throws -> Account {
        let result = try await peer.call("account/read", ["refreshToken": false], timeout: startTimeout)
        let account = result["account"]?.unlessNull
        return Account(
            isUsable: account != nil || result["requiresOpenaiAuth"]?.boolValue == false,
            plan: account?["planType"]?.stringValue?.capitalized
        )
    }

    private func locate() async throws -> URL {
        guard let executable = await runtime.locator.locate(Self.executableName) else {
            throw AgentError.unavailable(L("O Codex não está instalado.", "Codex is not installed."))
        }
        return executable
    }

    /// A short conversation with the app server that does not run a turn.
    private func withServer<Value: Sendable>(
        _ executable: URL, _ body: (CLIRPCPeer) async throws -> Value
    ) async throws -> Value {
        let channel = try await runtime.launch(executable, ["app-server"])
        defer { channel.stop(.finish) }
        let peer = CLIRPCPeer(channel, writesVersion: false)
        do {
            try await initialize(peer)
            return try await body(peer)
        } catch let error as CLIRPCError {
            throw AgentError.unavailable(error.message)
        }
    }

    private static func reason(_ error: any Error) -> String {
        switch error {
        case AgentError.unavailable(let reason): reason
        case AgentError.processFailed(_, let message): message
        default: L("O Codex não respondeu.", "Codex did not respond.")
        }
    }

    private func initialize(_ peer: CLIRPCPeer) async throws {
        _ = try await peer.call("initialize", [
            "clientInfo": ["name": "nocthly", "title": "Nocthly", "version": "1.0"],
        ], timeout: startTimeout)
        try await peer.notify("initialized")
    }

    // MARK: - A turn

    private struct ActiveTurn: Sendable {
        var thread: String
        var turn: String
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        cliStream { emit in
            let executable = try await locate()
            let command = try await CLIBridge.command(for: request, from: bridge)
            let channel = try await runtime.launch(
                executable, ["app-server"], secrets: command.map { Array($0.environment.values) } ?? []
            )
            let active = MutexBox<ActiveTurn?>(nil)
            try await withCLICleanUp {
                do {
                    let reason = try await run(request, command, CLIRPCPeer(channel, writesVersion: false), active, emit)
                    await channel.finish(reason, emit)
                } catch let error as CLIRPCError {
                    channel.stop(.finish)
                    throw AgentError.unavailable(channel.redact(error.message))
                } catch where !(error is CancellationError) {
                    channel.stop(.terminate)
                    throw error
                }
            } onCancel: {
                if let turn = active.withLock({ $0 }) { await Self.interrupt(turn, channel) }
                channel.stop(.terminate)
            }
        }
    }

    private func run(
        _ request: AgentRequest, _ command: BridgeCommand?, _ peer: CLIRPCPeer, _ active: MutexBox<ActiveTurn?>,
        _ emit: @Sendable (AgentEvent) -> Void
    ) async throws -> StopReason {
        try await initialize(peer)
        guard try await readAccount(peer).isUsable else { throw AgentError.unauthorized(.codexCLI) }

        let configuration = await configuration(peer)
        let settings = Self.threadSettings(
            request, command: command, folder: runtime.workspace, otherServers: Self.otherServerNames(configuration)
        )
        let opened = try await openThread(request.sessionID, keepsSession: request.keepsSession, settings, peer)
        let thread = opened.id
        emit(.session(id: thread))
        let effort = await effort(for: request, in: opened, configuration, peer)

        let prompt = CLIPrompt(request.messages, resuming: opened.isResumed ? id : nil)
        var mapper = CodexTurnMapper()
        func handle(_ message: CLIRPCMessage) async throws {
            switch message {
            case .notification(let method, let params):
                guard params["threadId"]?.stringValue ?? thread == thread else { return }
                mapper.read(method, params).forEach(emit)
            case .request(let id, let method, _): try await answer(id, method, peer)
            case .result, .failure: break
            }
        }

        var turn: [String: JSONValue] = ["threadId": .string(thread), "input": .array(Self.input(prompt))]
        if !request.model.isEmpty { turn["model"] = .string(request.model) }
        if let effort { turn["effort"] = .string(effort.rawValue) }
        let started = try await peer.call("turn/start", .object(turn), onMessage: handle)
        if let turn = started["turn"]?["id"]?.stringValue {
            active.withLock { $0 = ActiveTurn(thread: thread, turn: turn) }
        }
        while mapper.outcome == nil { try await handle(try await peer.next()) }
        active.withLock { $0 = nil }
        switch mapper.outcome {
        case .completed(let reason)?: return reason
        case .failed(let error)?: throw error
        case nil: return .endTurn
        }
    }

    private struct OpenThread {
        var id: String
        var isResumed: Bool
        /// The model Codex says the thread uses.
        var model: String?
    }

    /// Continues the saved thread, or starts one when there is none or Codex no longer has it.
    private func openThread(
        _ session: String?, keepsSession: Bool, _ settings: [String: JSONValue], _ peer: CLIRPCPeer
    ) async throws -> OpenThread {
        if let session {
            var parameters = settings
            parameters["threadId"] = .string(session)
            parameters["excludeTurns"] = true
            if let resumed = try? await peer.call("thread/resume", .object(parameters), timeout: startTimeout),
                let id = resumed["thread"]?["id"]?.stringValue {
                return OpenThread(id: id, isResumed: true, model: resumed["model"]?.stringValue)
            }
            try Task.checkCancellation()
        }
        var settings = settings
        if !keepsSession { settings["ephemeral"] = true }
        let result = try await peer.call("thread/start", .object(settings), timeout: startTimeout)
        guard let id = result["thread"]?["id"]?.stringValue else {
            throw AgentError.invalidResponse(result.jsonString)
        }
        return OpenThread(id: id, isResumed: false, model: result["model"]?.stringValue)
    }

    /// The level to send, or nil to leave the thread as it is.
    ///
    /// A level stays with its thread, so going back to automatic on one that goes on takes saying which level that is.
    private func effort(
        for request: AgentRequest, in thread: OpenThread, _ configuration: JSONValue, _ peer: CLIRPCPeer
    ) async -> ReasoningEffort? {
        let own = Self.ownEffort(configuration)
        // The person's Codex may be set to a level that makes it do more than think, such as "ultra".
        let isOwnFine = own.map(ReasoningEffort.known.contains) ?? true
        if request.effort == nil, !thread.isResumed, isOwnFine { return nil }
        guard let model = request.model.isEmpty ? thread.model : request.model else { return nil }
        // Someone is waiting for the answer: better one with the thread's own level than a late one.
        if listed.withLock({ $0[model] }) == nil { _ = try? await listModels(peer, timeout: min(startTimeout, .seconds(5))) }
        guard let info = listed.withLock({ $0[model] })?.info else { return nil }
        return request.effort.flatMap(info.effort(closestTo:)) ?? Self.automaticEffort(info, configuration)
    }

    /// What a new thread uses when Nocthly sends no level: the one in the person's own Codex, or the model's default.
    private static func automaticEffort(_ model: ModelInfo, _ configuration: JSONValue) -> ReasoningEffort? {
        ownEffort(configuration).flatMap { model.efforts.contains($0) ? $0 : nil } ?? model.defaultEffort
    }

    private static func ownEffort(_ configuration: JSONValue) -> ReasoningEffort? {
        configuration["model_reasoning_effort"]?.stringValue.map(ReasoningEffort.init)
    }

    /// The user's own Codex configuration. It can hold secrets: only read single values from it, and keep none.
    private func configuration(_ peer: CLIRPCPeer) async -> JSONValue {
        let parameters: JSONValue = ["includeLayers": false, "cwd": .string(runtime.workspace.path)]
        let result = try? await peer.call("config/read", parameters, timeout: startTimeout)
        return result?["config"] ?? [:]
    }

    /// The names, and only the names, of the tool servers in that configuration, to keep them out of Nocthly's
    /// turns: their actions would not go through Nocthly's approvals.
    private static func otherServerNames(_ configuration: JSONValue) -> [String] {
        let servers = configuration["mcp_servers"]?.objectValue ?? [:]
        return servers.keys.filter { $0 != CLIBridge.serverName }.sorted()
    }

    private func answer(_ id: JSONValue, _ method: String, _ peer: CLIRPCPeer) async throws {
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            try await peer.respond(id, ["decision": "decline"])
        case "item/permissions/requestApproval": try await peer.respond(id, ["permissions": [:]])
        case "mcpServer/elicitation/request": try await peer.respond(id, ["action": "decline", "content": nil])
        case "item/tool/requestUserInput": try await peer.respond(id, ["answers": [:]])
        case "execCommandApproval", "applyPatchApproval": try await peer.respond(id, ["decision": "denied"])
        default: try await peer.refuse(id, method)
        }
    }

    /// Asks Codex to stop, so the thread is saved as interrupted, and gives it a moment to do so.
    private static func interrupt(_ turn: ActiveTurn, _ channel: ProcessChannel) async {
        let request = CLIRPCPeer.line([
            "id": "nocthly-interrupt", "method": "turn/interrupt",
            "params": ["threadId": .string(turn.thread), "turnId": .string(turn.turn)],
        ], writesVersion: false)
        try? await withCLITimeout(.seconds(1)) {
            try await channel.send(request)
            while let line = try await channel.nextLine() {
                if case .notification("turn/completed", _)? = CLIRPCMessage(line) { return }
            }
        }
    }

    // MARK: - Parameters

    static func threadSettings(
        _ request: AgentRequest, command: BridgeCommand?, folder: URL, otherServers: [String]
    ) -> [String: JSONValue] {
        var servers = Dictionary(uniqueKeysWithValues: otherServers.map { ($0, JSONValue.object(["enabled": false])) })
        if let command {
            servers[CLIBridge.serverName] = [
                "command": .string(command.path), "args": .array(command.arguments.map(JSONValue.string)),
                "env": .object(command.environment.mapValues(JSONValue.string)), "enabled": true,
                // Nocthly asks the user itself, and may wait ten minutes for the answer.
                "default_tools_approval_mode": "approve", "startup_timeout_sec": 20, "tool_timeout_sec": 900,
            ]
        }
        // `notify` is a program of the user's that would get every answer, and could show it as a notification.
        var config: [String: JSONValue] = ["web_search": "disabled", "project_doc_max_bytes": 0, "notify": []]
        for feature in [
            "shell_tool", "unified_exec", "view_image", "apps", "plugins", "multi_agent", "hooks",
            "image_generation", "browser_use", "computer_use", "goals", "memories",
        ] {
            config["features.\(feature)"] = false
        }
        if !servers.isEmpty { config["mcp_servers"] = .object(servers) }

        var settings: [String: JSONValue] = [
            "cwd": .string(folder.path), "approvalPolicy": "never", "sandbox": "read-only", "config": .object(config),
        ]
        if !request.model.isEmpty { settings["model"] = .string(request.model) }
        if !request.system.isEmpty { settings["baseInstructions"] = .string(request.system) }
        return settings
    }

    static func input(_ prompt: CLIPrompt) -> [JSONValue] {
        let text: [JSONValue] = prompt.text.isEmpty ? [] : [["type": "text", "text": .string(prompt.text)]]
        return text + prompt.images.map { image in
            [
                "type": "image",
                "url": .string("data:\(image.mimeType);base64,\(image.data.base64EncodedString())"),
            ]
        }
    }
}
