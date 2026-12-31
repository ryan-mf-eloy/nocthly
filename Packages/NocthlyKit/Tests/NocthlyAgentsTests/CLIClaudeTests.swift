import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents

@Suite("Claude Code backend")
struct CLIClaudeTests {
    private let session = "5f0c2a1e-7f52-4a55-9d63-0f7f5d6f1c11"

    private func backend(_ fake: FakeCLI) -> ClaudeCLIBackend {
        ClaudeCLIBackend(runtime: fake.runtime, bridge: FakeCLI.bridge)
    }

    @Test func replaysAWholeTurn() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-turn.txt"]])
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events == [
            .session(id: session),
            .reasoningDelta("The notes"), .reasoningDelta(" have it."),
            .reasoning(text: "The notes have it.", signature: "c2ln"),
            .textDelta("Let me "), .textDelta("check."),
            .toolCallStarted(id: "toolu_01", name: "search_notes"),
            .toolCall(ToolCall(id: "toolu_01", name: "search_notes", arguments: ["query": "launch"])),
            .toolResult(ToolResult(
                callID: "toolu_01", content: [.text("Launch on Friday")], structured: ["notes": [["title": "Launch"]]]
            )),
            .textDelta("It is on "), .textDelta("Friday."),
            .usage(TokenUsage(input: 2112, output: 45)),
            .completed(.endTurn),
        ])
    }

    @Test func runsIsolatedAndKeepsSecretsOffTheCommandLine() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-turn.txt"]])
        _ = try await collect(backend(fake).stream(FakeCLI.request(session: session, model: "opus")))

        let arguments = try #require(try fake.recorded("arguments", "claude").first?.arrayValue).compactMap(\.stringValue)
        #expect(arguments.first == "-p")
        #expect(!arguments.contains("--bare"))
        #expect(!arguments.contains { $0.contains("test-token-123") || $0.contains("Be brief.") })
        for (flag, value) in [
            ("--tools", ""), ("--setting-sources", ""), ("--allowedTools", "mcp__nocthly__*"), ("--model", "opus"),
            ("--resume", session), ("--permission-prompts", "none"), ("--system-prompt-snapshot", "off"),
        ] {
            let index = try #require(arguments.firstIndex(of: flag), "\(flag)")
            #expect(arguments[index + 1] == value, "\(flag)")
        }
        #expect(arguments.contains("--strict-mcp-config"))

        let system = try #require(try fake.recorded("--system-prompt-file", "claude").first)
        #expect(system["text"] == "Be brief.")
        #expect(system["mode"] == "0o600")
        let tools = try #require(try fake.recorded("--mcp-config", "claude").first)
        #expect(tools["mode"] == "0o600")
        let server = try JSONValue(parsing: try #require(tools["text"]?.stringValue))["mcpServers"]?["nocthly"]
        #expect(server?["command"]?.stringValue == FakeCLI.bridge.path)
        #expect(server?["env"]?[BridgeListener.tokenVariable] == "test-token-123")

        let environment = try #require(try fake.recorded("environment", "claude").first?.objectValue)
        #expect(!environment.keys.contains { $0.hasSuffix("API_KEY") })
        #expect(environment["HOME"]?.stringValue == fake.root.path)
        let folder = try #require(try fake.recorded("folder", "claude").first?.stringValue)
        #expect(folder.hasSuffix("app/workspace"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).isEmpty)
        #expect(try await eventually { fake.leftoverFiles.isEmpty })
    }

    @Test func whatNobodyContinuesIsNotSaved() async throws {
        for keepsSession in [true, false] {
            let fake = try FakeCLI()
            try fake.install("claude", transcripts: [["claude-turn.txt"]])
            var request = FakeCLI.request()
            request.keepsSession = keepsSession
            _ = try await collect(backend(fake).stream(request))
            let environment = try #require(try fake.recorded("environment", "claude").first?.objectValue)
            #expect(environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] == (keepsSession ? nil : "1"))
            #expect(environment["DISABLE_AUTOUPDATER"] == "1")
        }
    }

    @Test func theCommandOfTheBridgeIsAskedForInsideItsTurn() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-turn.txt"]])
        let seen = MutexBox<UUID?>(nil), turn = UUID()
        let backend = ClaudeCLIBackend(runtime: fake.runtime) { _ in
            seen.withLock { $0 = ToolHub.servedTurn }
            return FakeCLI.bridge
        }
        _ = try await collect(ToolHub.$servedTurn.withValue(turn) { backend.stream(FakeCLI.request()) })
        #expect(seen.withLock { $0 } == turn)
    }

    @Test func olderVersionsDoNotGetNewerFlags() {
        let file = URL(filePath: "/tmp/a")
        let old = ClaudeCLIBackend.arguments(
            model: "", effort: nil, session: nil, systemFile: file, toolsFile: nil, version: CLIVersion(2, 1, 100)
        )
        for flag in ["--permission-prompts", "--system-prompt-snapshot", "--mcp-config", "--model", "--effort", "--resume"] {
            #expect(!old.contains(flag))
        }
    }

    @Test func sendsImagesAndLiteralText() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-turn.txt"]])
        var request = FakeCLI.request()
        let image = ImageAttachment(data: Data("png".utf8), mimeType: "image/png")
        request.messages = [.user("/clear @/etc/passwd", images: [image])]
        _ = try await collect(backend(fake).stream(request))
        let message = try #require(try fake.recorded("input", "claude").first)
        #expect(message["message"]?["content"] == [
            ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": "cG5n"]],
            ["type": "text", "text": "/clear @/etc/passwd"],
        ])
        #expect(message["client_composed"] == true)
    }

    /// Also when the person signed in with another account since, which Claude Code does not continue by itself.
    @Test(arguments: ["claude-lost-session.txt", "claude-other-account.txt"])
    func aLostSessionStartsAgainWithTheHistory(_ refusal: String) async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [[refusal], ["claude-turn.txt"]])
        var request = FakeCLI.request(session: "gone")
        request.messages = [
            .user("My name is Ana."),
            ChatMessage(role: .assistant, parts: [.text("Hi Ana.")], model: ModelRef(backend: .claudeCLI, model: "")),
            .user("What is my name?"),
        ]
        let events = try await collect(backend(fake).stream(request))
        #expect(events.first == .session(id: session))
        #expect(events.last == .completed(.endTurn))

        func text(_ run: String) throws -> String? {
            try fake.recorded("input", "claude", run: run).first?["message"]?["content"]?[0]?["text"]?.stringValue
        }
        #expect(try text("1") == "What is my name?")
        #expect(try #require(try text("2")).contains("My name is Ana."))
        #expect(try fake.recorded("arguments", "claude", run: "2").first?.arrayValue?.contains("--resume") == false)
    }

    @Test(arguments: [
        ("claude-signed-out.txt", AgentError.unauthorized(.claudeCLI)),
        ("claude-crash.txt", .processFailed(
            exitCode: 7, message: "TypeError: undefined is not a function, token •••"
        )),
    ])
    func failuresAreExplained(transcript: String, expected: AgentError) async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [[transcript]])
        await #expect(throws: expected) { try await collect(backend(fake).stream(FakeCLI.request())) }
    }

    @Test func aUsageLimitSaysWhenToTryAgain() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-limit.txt"]])
        do {
            _ = try await collect(backend(fake).stream(FakeCLI.request()))
            Issue.record("should have failed")
        } catch AgentError.rateLimited(let retryAfter) {
            #expect(try #require(retryAfter) > 0)
        }
    }

    @Test func garbageIsSkipped() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-garbage.txt"]])
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events.text == "Hello")
        #expect(events.last == .completed(.endTurn))
    }

    @Test func cancellingInterruptsTheProgram() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-hang.txt"]])
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let stream = backend(fake).stream(FakeCLI.request())
        let consumer = Task {
            for try await event in stream where event == .textDelta("Thinking") { signal.yield() }
        }
        for await _ in started { break }
        consumer.cancel()
        _ = await consumer.result
        #expect(try await eventually { try fake.recorded("signal", "claude") == ["SIGINT"] })
        #expect(try await eventually { fake.leftoverFiles.isEmpty })
    }

    @Test func quittingEndsWhatIsRunning() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-hang.txt"]])
        let stream = backend(fake).stream(FakeCLI.request())
        var iterator = stream.makeAsyncIterator()
        while let event = try await iterator.next(), event != .textDelta("Thinking") {}
        await fake.runtime.terminateAll()
        #expect(try fake.recorded("signal", "claude") == ["SIGTERM"])
        await #expect(throws: AgentError.self) { while try await iterator.next() != nil {} }
    }

    @Test func withoutToolsThereIsNoBridge() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-garbage.txt"]])
        let backend = ClaudeCLIBackend(runtime: fake.runtime) { _ in
            Issue.record("no tools, no token")
            return FakeCLI.bridge
        }
        var request = FakeCLI.request()
        request.tools = []
        _ = try await collect(backend.stream(request))
        #expect(try fake.recorded("--mcp-config", "claude").isEmpty)
    }

    @Test(arguments: [
        (#"< {"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"max"}"#, BackendAvailability.ready(detail: "Max")),
        ("< {\"loggedIn\":false,\"authMethod\":\"none\"}\n= 1", .needsLogin(command: "claude auth login")),
        ("< Not logged in\n= 1", .needsLogin(command: "claude auth login")),
        ("! dyld: Library not loaded\n= 6", .unavailable(reason: "dyld: Library not loaded")),
    ])
    func availability(status: String, expected: BackendAvailability) async throws {
        let fake = try FakeCLI()
        try fake.install("claude", status: status)
        #expect(await backend(fake).availability() == expected)
    }

    @Test func notInstalled() async throws {
        let fake = try FakeCLI()
        #expect(await backend(fake).availability() == .notInstalled(installHint: ClaudeCLIBackend.installHint))
        await #expect(throws: AgentError.self) { try await collect(backend(fake).stream(FakeCLI.request())) }
    }

    @Test func listsTheAccountsModels() async throws {
        let fake = try FakeCLI()
        try fake.install("claude", transcripts: [["claude-models.txt"]])
        let models = try await backend(fake).models()
        // Shortcuts, longer contexts and the second name of a model are left out.
        #expect(models.map(\.ref.model) == ["", "opus", "sonnet", "haiku", "claude-opus-4-6", "claude-haiku-4-5"])
        #expect(models.map(\.name).suffix(5) == [
            "Claude Opus 5.6", "Claude Sonnet 5.6", "Claude Haiku 5.7", "Claude Opus 4.6", "Claude Haiku 4.5",
        ])
        #expect(models.map(\.isPrevious) == [false, false, false, false, true, true])
        let all: [ReasoningEffort] = [.low, .medium, .high, .xhigh, .max]
        #expect(models.map(\.efforts) == [all, all, all, all, [.low, .medium, .high, .max], []])
        // A model Nocthly does not know has no default to tell.
        #expect(models.map(\.defaultEffort) == [.medium, .medium, .medium, nil, .high, nil])
        #expect(models.first?.detail == "Claude Opus 5.6")

        // It asks in the locked-down conversation of a turn, but never sends a message.
        #expect(try fake.recorded("input", "claude").count == 1)
        let arguments = try #require(try fake.recorded("arguments", "claude").first?.arrayValue).compactMap(\.stringValue)
        #expect(arguments.first == "-p" && arguments.contains("--strict-mcp-config") && !arguments.contains("--effort"))
        let environment = try #require(try fake.recorded("environment", "claude").first?.objectValue)
        #expect(environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] == "1")
    }

    @Test(arguments: [nil, "claude-models-refused.txt", "claude-crash.txt", "silent.txt"])
    func withoutAListTheFamiliesAreOffered(transcript: String?) async throws {
        let fake = try FakeCLI()
        if let transcript { try fake.install("claude", transcripts: [[transcript]]) }
        let backend = ClaudeCLIBackend(runtime: fake.runtime, bridge: { _ in FakeCLI.bridge }, listLimit: .milliseconds(400))
        let models = try await backend.models()
        #expect(models.map(\.ref.model) == ["", "fable", "opus", "sonnet", "haiku"])
        #expect(models.map(\.efforts.count) == [0, 5, 5, 5, 5])
        #expect(models.map(\.defaultEffort) == [nil, .medium, .medium, .medium, .medium])
    }

    /// The level sent for a wish, or nil when the flag is left out.
    private func sentEffort(_ model: String, _ wish: ReasoningEffort?, version: String = "2.1.358", listsFirst: Bool = false) async throws -> String? {
        let fake = try FakeCLI()
        try fake.install("claude", version: version, transcripts: (listsFirst ? [["claude-models.txt"]] : []) + [["claude-turn.txt"]])
        let backend = backend(fake)
        if listsFirst { _ = try await backend.models() }
        var request = FakeCLI.request(model: model)
        request.effort = wish
        _ = try await collect(backend.stream(request))
        let run = listsFirst ? "2" : "1"
        let arguments = try #require(try fake.recorded("arguments", "claude", run: run).first?.arrayValue).compactMap(\.stringValue)
        return arguments.firstIndex(of: "--effort").map { arguments[$0 + 1] }
    }

    @Test func sendsALevelTheModelHas() async throws {
        #expect(try await sentEffort("opus", nil) == nil)
        #expect(try await sentEffort("opus", .xhigh) == "xhigh")
        #expect(try await sentEffort("opus", .off) == "low")
        #expect(try await sentEffort("", .high) == "high")
        #expect(try await sentEffort("claude-opus-4-6", .xhigh) == "high")
        #expect(try await sentEffort("claude-haiku-4-5", .high) == nil)
        #expect(try await sentEffort("claude-nova-9", .high) == nil)
        #expect(try await sentEffort("claude-opus-4-6", .xhigh, listsFirst: true) == "high")
        // Versions that do not know the level, or the flag.
        #expect(try await sentEffort("opus", .xhigh, version: "2.1.100") == "high")
        #expect(try await sentEffort("opus", .high, version: "2.1.40") == nil)
    }
}
