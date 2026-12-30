import Foundation
import NocthlyCore

/// Gemini through the user's own Antigravity CLI, unmodified and signed in by the user in the terminal.
///
/// Each turn starts `agy acp`, continues the saved session and sends one prompt over the Agent Client Protocol.
/// Nocthly offers it no files and no terminal, keeps it in the mode that asks before acting, and answers no to
/// everything but Nocthly's own tools.
public struct AntigravityBackend: AgentBackend {
    public let id = BackendID.antigravityCLI
    public let runsToolLoop = true

    public static let executableName = "agy"
    public static let loginCommand = "agy login"
    public static let installHint = "https://antigravity.google"

    private let runtime: CLIRuntime
    private let bridge: BridgeCommandProvider?
    private let startTimeout: Duration

    /// - Parameter bridge: gives the command of the tool server for each turn. Nil runs without tools.
    public init(runtime: CLIRuntime, bridge: BridgeCommandProvider?) {
        self.init(runtime: runtime, bridge: bridge, startTimeout: .seconds(45))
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

    private static let authenticationRequired = -32000

    // MARK: - State of the app

    public func availability() async -> BackendAvailability {
        guard let executable = await runtime.locator.locate(Self.executableName) else {
            return .notInstalled(installHint: Self.installHint)
        }
        do {
            let (peer, capabilities) = try await connect(executable, secrets: [])
            defer { peer.channel.stop(.finish) }
            if isPresent(capabilities["auth"]?["status"]) {
                let status = try await peer.call("auth/status", [:], timeout: startTimeout)
                switch status["state"]?.stringValue {
                case "unauthenticated"?: return .needsLogin(command: Self.loginCommand)
                default: return .ready(detail: Self.account(status))
                }
            }
            let status = try? await runtime.run(executable, ["login", "--status"])
            return status?.exit == .code(1) ? .needsLogin(command: Self.loginCommand) : .ready(detail: nil)
        } catch AgentError.unauthorized {
            return .needsLogin(command: Self.loginCommand)
        } catch AgentError.unavailable(let reason) {
            return .unavailable(reason: reason)
        } catch AgentError.processFailed(_, let message) {
            return .unavailable(reason: message)
        } catch {
            return .unavailable(reason: L("O Antigravity não respondeu.", "Antigravity did not respond."))
        }
    }

    /// The plan or account name, unless it is an e-mail address.
    private static func account(_ status: JSONValue) -> String? {
        let accounts = status["accounts"]?.arrayValue ?? []
        let account = accounts.first { $0["active"]?.boolValue == true } ?? accounts.first
        return account?["label"]?.stringValue.flatMap { $0.contains("@") ? nil : $0 }
    }

    public func models() async throws -> [ModelInfo] {
        let (peer, capabilities) = try await connect(try await locate(), secrets: [])
        defer { peer.channel.stop(.finish) }
        let session = try await translatingErrors(peer) {
            try await peer.call("session/new", [
                "cwd": .string(runtime.workspace.path), "mcpServers": [],
            ], timeout: startTimeout)
        }
        let images = capabilities["promptCapabilities"]?["image"]?.boolValue ?? false
        let standard = ACPOption.Choice(value: "", name: L("Padrão da sua conta", "Your account's default"))
        return ([standard] + (ACPOption("model", in: session)?.choices ?? [])).map { choice in
            ModelInfo(ref: ModelRef(backend: id, model: choice.value), name: choice.name, supportsImages: images)
        }
    }

    private func locate() async throws -> URL {
        guard let executable = await runtime.locator.locate(Self.executableName) else {
            throw AgentError.unavailable(L("O Antigravity não está instalado.", "Antigravity is not installed."))
        }
        return executable
    }

    // MARK: - Connecting

    /// Settings for this run only: they are never saved, and the user's own stay as they are. "strict" makes the
    /// app ask before every tool, whatever the user allowed elsewhere, so each one is decided here.
    static let settings: JSONValue = [
        "agentMode": "", "toolPermission": "strict", "allowNonWorkspaceAccess": false,
        "permissions": ["deny": ["command(*)", "write_file(*)", "read_url(*)", "execute_url(*)"]],
    ]

    /// Starts the program and agrees on the protocol. Returns what it can do.
    private func connect(
        _ executable: URL, secrets: [String]
    ) async throws -> (peer: CLIRPCPeer, capabilities: JSONValue) {
        do {
            return try await connect(executable, ["--settings", Self.settings.jsonString, "acp"], secrets)
        } catch AgentError.processFailed {
            // A version that does not take the settings here. The mode and the refusals below still apply.
            return try await connect(executable, ["acp"], secrets)
        }
    }

    private func connect(
        _ executable: URL, _ arguments: [String], _ secrets: [String]
    ) async throws -> (peer: CLIRPCPeer, capabilities: JSONValue) {
        let peer = CLIRPCPeer(try await runtime.launch(executable, arguments, secrets: secrets), writesVersion: true)
        do {
            let result = try await translatingErrors(peer) {
                try await peer.call("initialize", [
                    "protocolVersion": 1,
                    "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
                    "clientInfo": ["name": "nocthly", "title": "Nocthly", "version": "1.0"],
                ], timeout: startTimeout)
            }
            guard result["protocolVersion"]?.intValue == 1 else {
                throw AgentError.unavailable(L(
                    "Esta versão do Antigravity usa um protocolo que o Nocthly não conhece.",
                    "This version of Antigravity uses a protocol Nocthly does not know."
                ))
            }
            return (peer, result["agentCapabilities"] ?? [:])
        } catch {
            peer.channel.stop(.terminate)
            throw error
        }
    }

    private func translatingErrors<Value>(_ peer: CLIRPCPeer, _ body: () async throws -> Value) async throws -> Value {
        do { return try await body() } catch let error as CLIRPCError {
            if error.code == Self.authenticationRequired { throw AgentError.unauthorized(id) }
            throw AgentError.unavailable(peer.channel.redact(error.message))
        }
    }

    private func isPresent(_ value: JSONValue?) -> Bool { value.map { !$0.isNull } ?? false }

    // MARK: - A turn

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        cliStream { emit in
            let executable = try await locate()
            let command = try await CLIBridge.command(for: request, from: bridge)
            let (peer, capabilities) = try await connect(
                executable, secrets: command.map { Array($0.environment.values) } ?? []
            )
            let channel = peer.channel
            let prompting = MutexBox<String?>(nil)
            try await withCLICleanUp {
                do {
                    let reason = try await translatingErrors(peer) {
                        try await run(request, command, peer, capabilities, prompting, emit)
                    }
                    await channel.finish(reason, emit)
                } catch where !(error is CancellationError) {
                    channel.stop(.terminate)
                    throw error
                }
            } onCancel: {
                if let session = prompting.withLock({ $0 }) { await Self.cancel(session, channel) }
                channel.stop(.terminate)
            }
        }
    }

    private func run(
        _ request: AgentRequest, _ command: BridgeCommand?, _ peer: CLIRPCPeer, _ capabilities: JSONValue,
        _ prompting: MutexBox<String?>, _ emit: @Sendable (AgentEvent) -> Void
    ) async throws -> StopReason {
        let instructions = Self.instructions(request.system, capabilities)
        var parameters = Self.sessionParameters(command: command, folder: runtime.workspace)
        parameters["systemPrompt"] = instructions
        let session = try await openSession(request.sessionID, parameters, capabilities, peer)
        let choices = try await selectModel(request.model, session, peer)
        try await requireAskingMode(session.id, choices, peer)
        emit(.session(id: session.id))

        var prompt = CLIPrompt(request.messages, resuming: session.isResumed ? id : nil)
        if instructions == nil, !request.system.isEmpty {
            prompt.text = "<instructions>\n\(request.system)\n</instructions>\n\n\(prompt.text)"
        }
        let takesImages = capabilities["promptCapabilities"]?["image"]?.boolValue ?? false
        if !takesImages, !prompt.images.isEmpty {
            prompt.text += "\n\n[An image was attached, but this app cannot receive images. Say so to the user.]"
        }

        let home = await runtime.locator.environment()["HOME"] ?? NSHomeDirectory()
        var mapper = ACPTurnMapper(toolNames: request.tools.map(\.name), home: home)
        prompting.withLock { $0 = session.id }
        let result = try await peer.call("session/prompt", [
            "sessionId": .string(session.id), "prompt": .array(Self.blocks(prompt, images: takesImages)),
        ]) { message in
            switch message {
            case .notification("session/update", let params) where params["sessionId"]?.stringValue == session.id:
                mapper.read(params["update"] ?? .null).forEach(emit)
                if mapper.brokeRules {
                    throw AgentError.unavailable(L(
                        "O Antigravity agiu sem pedir permissão, então o Nocthly o interrompeu.",
                        "Antigravity acted without asking for permission, so Nocthly stopped it."
                    ))
                }
            case .request(let id, "session/request_permission", let params):
                let outcome: JSONValue = mapper.answer(params).map {
                    ["outcome": "selected", "optionId": .string($0)]
                } ?? ["outcome": "cancelled"]
                try await peer.respond(id, ["outcome": outcome])
            case .request(let id, let method, _): try await peer.refuse(id, method)
            default: break
            }
        }
        prompting.withLock { $0 = nil }
        if let usage = result["usage"], let input = usage["inputTokens"]?.intValue {
            emit(.usage(TokenUsage(input: input, output: usage["outputTokens"]?.intValue ?? 0)))
        }
        return Self.stopReason(result["stopReason"]?.stringValue)
    }

    private struct Session {
        var id: String
        var isResumed: Bool
        var setup: JSONValue
    }

    /// Continues the saved session, or starts one when there is none or the app no longer has it.
    private func openSession(
        _ saved: String?, _ parameters: [String: JSONValue], _ capabilities: JSONValue, _ peer: CLIRPCPeer
    ) async throws -> Session {
        if let saved {
            var parameters = parameters
            parameters["sessionId"] = .string(saved)
            let method = isPresent(capabilities["sessionCapabilities"]?["resume"]) ? "session/resume"
                : capabilities["loadSession"]?.boolValue == true ? "session/load" : nil
            if let method {
                do {
                    let setup = try await peer.call(method, .object(parameters), timeout: startTimeout)
                    return Session(id: saved, isResumed: true, setup: setup)
                } catch let error as CLIRPCError where error.code != Self.authenticationRequired {}
            }
        }
        let setup = try await peer.call("session/new", .object(parameters), timeout: startTimeout)
        guard let id = setup["sessionId"]?.stringValue else { throw AgentError.invalidResponse(setup.jsonString) }
        return Session(id: id, isResumed: false, setup: setup)
    }

    /// Returns the session's setup after the change.
    private func selectModel(_ model: String, _ session: Session, _ peer: CLIRPCPeer) async throws -> JSONValue {
        guard !model.isEmpty, let option = ACPOption("model", in: session.setup), option.current != model else {
            return session.setup
        }
        let result = try await peer.call("session/set_config_option", [
            "sessionId": .string(session.id), "configId": .string(option.id), "value": .string(model),
        ], timeout: startTimeout)
        guard var setup = session.setup.objectValue else { return result }
        if let options = result["configOptions"], !options.isNull { setup["configOptions"] = options }
        return .object(setup)
    }

    /// Antigravity starts in a mode that approves edits and commands by itself. Nocthly only works with the one
    /// that asks, and would rather not run than run without it.
    private func requireAskingMode(_ session: String, _ setup: JSONValue, _ peer: CLIRPCPeer) async throws {
        let asking = "default"
        let failure = AgentError.unavailable(L(
            "Não foi possível pôr o Antigravity no modo que pede permissão.",
            "Could not put Antigravity in the mode that asks for permission."
        ))
        if let option = ACPOption("mode", in: setup) {
            if option.current == asking { return }
            guard option.choices.contains(where: { $0.value == asking }) else { throw failure }
            let result = try await peer.call("session/set_config_option", [
                "sessionId": .string(session), "configId": .string(option.id), "value": .string(asking),
            ], timeout: startTimeout)
            if let changed = ACPOption("mode", in: result), changed.current != asking { throw failure }
        } else if let modes = setup["modes"], !modes.isNull {
            if modes["currentModeId"]?.stringValue == asking { return }
            let known = (modes["availableModes"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
            guard known.contains(asking) else { throw failure }
            _ = try await peer.call("session/set_mode", [
                "sessionId": .string(session), "modeId": .string(asking),
            ], timeout: startTimeout)
        }
    }

    /// Asks the agent to stop, so it can save the session, and gives it a moment to do so.
    private static func cancel(_ session: String, _ channel: ProcessChannel) async {
        let notice = CLIRPCPeer.line(
            ["method": "session/cancel", "params": ["sessionId": .string(session)]], writesVersion: true
        )
        try? await withCLITimeout(.seconds(1)) {
            try await channel.send(notice)
            while let line = try await channel.nextLine() {
                if case .result(_, let result)? = CLIRPCMessage(line), result["stopReason"] != nil { return }
            }
        }
    }

    // MARK: - Parameters

    static func sessionParameters(command: BridgeCommand?, folder: URL) -> [String: JSONValue] {
        var parameters: [String: JSONValue] = ["cwd": .string(folder.path), "mcpServers": []]
        if let command {
            let variables = command.environment.sorted { $0.key < $1.key }.map { name, value -> JSONValue in
                ["name": .string(name), "value": .string(value)]
            }
            parameters["mcpServers"] = [[
                "name": .string(CLIBridge.serverName), "command": .string(command.path),
                "args": .array(command.arguments.map(JSONValue.string)), "env": .array(variables),
            ]]
            // Otherwise the model has to open a file to learn what each tool does.
            parameters["_meta"] = ["antigravity": ["eagerMcpServers": [.string(CLIBridge.serverName)]]]
        }
        return parameters
    }

    /// The system prompt in the form the agent takes, or nil when it takes none.
    static func instructions(_ system: String, _ capabilities: JSONValue) -> JSONValue? {
        guard !system.isEmpty, let support = capabilities["sessionCapabilities"]?["systemPrompt"], !support.isNull
        else { return nil }
        let replaces = support["mode"]?["override"].map { !$0.isNull } ?? false
        return [
            "mode": .string(replaces ? "override" : "append"),
            "content": [["type": "text", "text": .string(system)]],
        ]
    }

    static func blocks(_ prompt: CLIPrompt, images takesImages: Bool) -> [JSONValue] {
        let text: [JSONValue] = prompt.text.isEmpty ? [] : [["type": "text", "text": .string(prompt.text)]]
        guard takesImages else { return text }
        return text + prompt.images.map { image in
            [
                "type": "image", "mimeType": .string(image.mimeType),
                "data": .string(image.data.base64EncodedString()),
            ]
        }
    }

    private static func stopReason(_ reason: String?) -> StopReason {
        switch reason {
        case "max_tokens", "max_turn_requests": .maxTokens
        case "refusal": .refusal
        case "cancelled": .cancelled
        default: .endTurn
        }
    }
}

/// One of the session's selectors, such as its model or its mode.
struct ACPOption: Hashable, Sendable {
    struct Choice: Hashable, Sendable {
        var value: String
        var name: String
    }

    var id: String
    var current: String?
    var choices: [Choice]

    init?(_ category: String, in setup: JSONValue) {
        let options = setup["configOptions"]?.arrayValue ?? []
        guard let option = options.first(where: { $0["category"]?.stringValue == category })
            ?? options.first(where: { $0["id"]?.stringValue == category }),
            let id = option["id"]?.stringValue else { return nil }
        self.id = id
        current = option["currentValue"]?.stringValue
        // Choices come as a list, or as a list of groups.
        let entries = (option["options"]?.arrayValue ?? []).flatMap { $0["options"]?.arrayValue ?? [$0] }
        choices = entries.compactMap { entry in
            entry["value"]?.stringValue.map { Choice(value: $0, name: entry["name"]?.stringValue ?? $0) }
        }
    }
}
