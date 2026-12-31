import Foundation
import NocthlyCore

/// Claude through the user's own Claude Code, unmodified and signed in by the user in the terminal.
///
/// Each turn is one `claude -p` run that continues the saved session. Its own tools are switched off, so the only
/// things it can do are Nocthly's tools, which it reaches through the bridge.
public struct ClaudeCLIBackend: AgentBackend {
    public let id = BackendID.claudeCLI
    public let runsToolLoop = true

    public static let executableName = "claude"
    public static let loginCommand = "claude auth login"
    public static let installHint = "https://claude.com/claude-code"

    private let runtime: CLIRuntime
    private let bridge: BridgeCommandProvider?
    private let listLimit: Duration
    private let versions = MutexBox<[URL: CLIVersion]>([:])
    /// What Claude Code last said about its models.
    private let listed = MutexBox<[String: ModelInfo]>([:])

    /// - Parameter bridge: gives the command of the tool server for each turn. Nil runs without tools.
    public init(runtime: CLIRuntime, bridge: BridgeCommandProvider?) {
        self.init(runtime: runtime, bridge: bridge, listLimit: .seconds(10))
    }

    /// The same bridge command for every turn.
    public init(runtime: CLIRuntime, bridge: BridgeCommand) {
        self.init(runtime: runtime) { _ in bridge }
    }

    init(runtime: CLIRuntime, bridge: BridgeCommandProvider?, listLimit: Duration) {
        self.runtime = runtime
        self.bridge = bridge
        self.listLimit = listLimit
    }

    public func availability() async -> BackendAvailability {
        guard let executable = await runtime.locator.locate(Self.executableName) else {
            return .notInstalled(installHint: Self.installHint)
        }
        do {
            let output = try await runtime.run(executable, ["auth", "status"])
            guard let status = try? JSONValue(parsing: output.text), let signedIn = status["loggedIn"]?.boolValue else {
                if output.exit == .code(0) { return .ready(detail: nil) }
                if output.exit == .code(1) { return .needsLogin(command: Self.loginCommand) }
                return .unavailable(reason: output.errors.isEmpty ? output.text : output.errors)
            }
            let plan = status["subscriptionType"]?.stringValue
            return signedIn ? .ready(detail: plan?.capitalized) : .needsLogin(command: Self.loginCommand)
        } catch {
            return .unavailable(reason: L(
                "O Claude Code não respondeu.", "Claude Code did not respond."
            ))
        }
    }

    /// The account's models, or the families every version knows when Claude Code does not say.
    public func models() async throws -> [ModelInfo] {
        guard let executable = await runtime.locator.locate(Self.executableName),
              let answer = try? await askForModels(executable),
              let models = ClaudeModels.read(answer) else { return ClaudeModels.families }
        listed.withLock { $0 = Dictionary(models.map { ($0.ref.model, $0) }, uniquingKeysWith: { first, _ in first }) }
        return models
    }

    /// Opens the conversation of a turn without ever sending a message, so nothing runs and nothing is counted.
    private func askForModels(_ executable: URL) async throws -> JSONValue {
        let arguments = Self.arguments(
            model: "", effort: nil, session: nil, systemFile: nil, toolsFile: nil, version: try await version(of: executable)
        )
        let channel = try await runtime.launch(
            executable, arguments, environment: Self.environment.merging(Self.unsaved) { $1 }
        )
        defer { channel.stop(.finish) }
        return try await withCLITimeout(listLimit) {
            try await channel.send(ClaudeModels.question)
            while let line = try await channel.nextLine() {
                if let message = try? JSONValue(parsing: line), let answer = ClaudeModels.answer(in: message) { return answer }
            }
            throw await channel.unexpectedEnd()
        }
    }

    /// The level to send for the one the person chose, or nil to leave it to Claude Code.
    private func effort(for request: AgentRequest) -> ReasoningEffort? {
        request.effort.flatMap { wish in
            (listed.withLock { $0[request.model] } ?? ClaudeModels.info(request.model))?.effort(closestTo: wish)
        }
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        cliStream { emit in
            guard let executable = await runtime.locator.locate(Self.executableName) else {
                throw AgentError.unavailable(L("O Claude Code não está instalado.", "Claude Code is not installed."))
            }
            let version = try await version(of: executable)
            if let session = request.sessionID {
                if try await run(request, session: session, executable, version, emit) { return }
            }
            guard try await run(request, session: nil, executable, version, emit) else {
                throw AgentError.invalidResponse(L("Sessão não encontrada.", "Session not found."))
            }
        }
    }

    /// False when `session` cannot be continued. Nothing has been emitted in that case.
    private func run(
        _ request: AgentRequest, session: String?, _ executable: URL, _ version: CLIVersion,
        _ emit: @Sendable (AgentEvent) -> Void
    ) async throws -> Bool {
        let command = try await CLIBridge.command(for: request, from: bridge)
        let secrets = command.map { Array($0.environment.values) } ?? []
        let channel = try await launch(request, session: session, command, executable, version, secrets)
        return try await withCLICleanUp {
            let prompt = CLIPrompt(request.messages, resuming: session == nil ? nil : id)
            try? await channel.send(Self.userMessage(prompt))
            channel.closeInput()

            var parser = ClaudeStreamParser()
            var strayOutput: [String] = []
            while parser.outcome == nil, let line = try await channel.nextLine() {
                guard let message = try? JSONValue(parsing: line), message.objectValue != nil else {
                    strayOutput = strayOutput.suffix(9) + [String(line.prefix(400))]
                    continue
                }
                parser.read(message).forEach(emit)
            }
            try Task.checkCancellation()
            switch parser.outcome {
            case .completed(let reason)?:
                await channel.finish(reason, emit)
                return true
            case .failed(let error)?:
                channel.stop(.finish)
                throw error
            case .sessionNotFound?:
                channel.stop(.finish)
                return false
            case nil:
                let error = await channel.unexpectedEnd(output: strayOutput.joined(separator: "\n"))
                if session != nil, ClaudeStreamParser.saysSessionIsLost(error.localizedDescription) { return false }
                throw error
            }
        } onCancel: {
            channel.stop(.interrupt)
        }
    }

    // MARK: - Launching

    private func launch(
        _ request: AgentRequest, session: String?, _ command: BridgeCommand?, _ executable: URL,
        _ version: CLIVersion, _ secrets: [String]
    ) async throws -> ProcessChannel {
        // In files, not arguments: other users of the Mac can read a command line.
        var files: [URL] = []
        let system = request.system.isEmpty ? "You are a helpful assistant." : request.system
        let systemFile = try runtime.writePrivateFile(Data(system.utf8), extension: "txt")
        files.append(systemFile)
        var toolsFile: URL?
        if let command {
            let file = try runtime.writePrivateFile(Data(Self.toolConfiguration(command).utf8), extension: "json")
            files.append(file)
            toolsFile = file
        }
        return try await runtime.launch(
            executable,
            Self.arguments(
                model: request.model, effort: effort(for: request), session: session, systemFile: systemFile,
                toolsFile: toolsFile, version: version
            ),
            environment: request.keepsSession ? Self.environment : Self.environment.merging(Self.unsaved) { $1 },
            secrets: secrets, files: files
        )
    }

    static func arguments(
        model: String, effort: ReasoningEffort?, session: String?, systemFile: URL?, toolsFile: URL?, version: CLIVersion
    ) -> [String] {
        var arguments = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages",
            // No built-in tools, and none of the user's hooks, skills, settings or other tool servers.
            "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
        ]
        if let systemFile { arguments += ["--system-prompt-file", systemFile.path] }
        if let toolsFile {
            arguments += [
                "--mcp-config", toolsFile.path, "--allowedTools", "mcp__\(CLIBridge.serverName)__*",
            ]
        }
        if version >= CLIVersion(2, 1, 257) {
            // Otherwise a resumed session keeps the instructions of its first turn.
            arguments += ["--system-prompt-snapshot", "off"]
        }
        if version >= CLIVersion(2, 1, 259) { arguments += ["--permission-prompts", "none"] }
        if !model.isEmpty { arguments += ["--model", model] }
        if let effort, version >= CLIVersion(2, 1, 49) {
            let hasExtraHigh = version >= CLIVersion(2, 1, 111)
            arguments += ["--effort", (effort == .xhigh && !hasExtraHigh ? .high : effort).rawValue]
        }
        if let session { arguments += ["--resume", session] }
        return arguments
    }

    static let environment = [
        "CLAUDE_AGENT_SDK_CLIENT_APP": "nocthly",
        "CLAUDE_CODE_DISABLE_CLAUDE_MDS": "1",
        "CLAUDE_CODE_DISABLE_AUTO_MEMORY": "1",
        "CLAUDE_CODE_DISABLE_ARTIFACT": "1",
        "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "1",
        "CLAUDE_CODE_DISABLE_TERMINAL_TITLE": "1",
        "CLAUDE_CODE_STARTUP_FAILURE_RESULTS": "1",
        "DISABLE_AUTOUPDATER": "1",
        "ENABLE_CLAUDEAI_MCP_SERVERS": "false",
        "ENABLE_TOOL_SEARCH": "false",
        // A tool may wait up to ten minutes for the user's approval.
        "CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS": "0",
        "CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT": "0",
    ]

    /// Keeps the conversation out of `~/.claude`. Unlike `--no-session-persistence`, older versions ignore it.
    static let unsaved = ["CLAUDE_CODE_SKIP_PROMPT_HISTORY": "1"]

    static func toolConfiguration(_ command: BridgeCommand) -> String {
        let server: JSONValue = [
            "type": "stdio", "command": .string(command.path),
            "args": .array(command.arguments.map(JSONValue.string)),
            "env": .object(command.environment.mapValues(JSONValue.string)),
        ]
        return JSONValue.object(["mcpServers": .object([CLIBridge.serverName: server])]).jsonString
    }

    static func userMessage(_ prompt: CLIPrompt) -> String {
        let images = prompt.images.map { image -> JSONValue in
            ["type": "image", "source": [
                "type": "base64", "media_type": .string(image.mimeType),
                "data": .string(image.data.base64EncodedString()),
            ]]
        }
        let text: [JSONValue] = prompt.text.isEmpty ? [] : [["type": "text", "text": .string(prompt.text)]]
        let message: JSONValue = [
            "type": "user", "message": ["role": "user", "content": .array(images + text)],
            "parent_tool_use_id": nil,
            // The text is already final: a leading "/" or an "@path" in it is not a command.
            "client_composed": true,
        ]
        return message.jsonString
    }

    private func version(of executable: URL) async throws -> CLIVersion {
        if let known = versions.withLock({ $0[executable] }) { return known }
        let version: CLIVersion
        do {
            let output = try await runtime.run(executable, ["--version"])
            guard let parsed = CLIVersion(output.text) else {
                throw AgentError.processFailed(
                    exitCode: output.exit.status, message: output.errors.isEmpty ? output.text : output.errors
                )
            }
            version = parsed
        } catch is CLITimeout {
            throw AgentError.unavailable(L("O Claude Code não respondeu.", "Claude Code did not respond."))
        }
        versions.withLock { $0[executable] = version }
        return version
    }
}

/// The first `1.2.3` in a program's version line.
struct CLIVersion: Hashable, Comparable, Sendable {
    var parts: [Int]

    init(_ parts: Int...) { self.parts = parts }

    init?(_ text: String) {
        guard let match = text.firstMatch(of: /(\d+)\.(\d+)\.(\d+)/) else { return nil }
        parts = [match.1, match.2, match.3].compactMap { Int($0) }
    }

    static func < (first: CLIVersion, second: CLIVersion) -> Bool {
        first.parts.lexicographicallyPrecedes(second.parts)
    }
}
