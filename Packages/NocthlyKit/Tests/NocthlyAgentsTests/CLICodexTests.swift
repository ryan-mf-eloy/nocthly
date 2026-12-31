import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents

@Suite("Codex backend")
struct CLICodexTests {
    private func backend(_ fake: FakeCLI, startTimeout: Duration = .seconds(30)) -> CodexBackend {
        CodexBackend(runtime: fake.runtime, bridge: { _ in FakeCLI.bridge }, startTimeout: startTimeout)
    }

    private func fake(_ transcript: String, start: [String] = ["codex-start.inc"]) throws -> FakeCLI {
        let fake = try FakeCLI()
        try fake.install("codex", transcripts: [start + [transcript]])
        return fake
    }

    @Test func replaysAWholeTurn() async throws {
        let fake = try fake("codex-turn.txt")
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events == [
            .session(id: "thr_1"),
            .reasoningDelta("Looking up"), .reasoning(text: "Looking up", signature: nil),
            .textDelta("Let me check."),
            .toolCallStarted(id: "call_1", name: "search_notes"),
            .toolCall(ToolCall(id: "call_1", name: "search_notes", arguments: ["query": "launch"])),
            .toolResult(ToolResult(
                callID: "call_1",
                content: [.text("Launch on Friday"), .link(url: "https://example.com/n", title: "Launch")],
                structured: ["count": 1]
            )),
            .usage(TokenUsage(input: 400, output: 20)),
            .textDelta("\n\nIt is on "), .textDelta("Friday."),
            .completed(.endTurn),
        ])
    }

    @Test func startsLockedDown() async throws {
        let fake = try fake("codex-turn.txt")
        _ = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(try fake.recorded("arguments", "codex") == [["app-server"]])
        let environment = try #require(try fake.recorded("environment", "codex").first?.objectValue)
        #expect(!environment.keys.contains { $0.hasSuffix("API_KEY") })

        let start = try #require(try fake.recorded("input", "codex").first { $0["method"] == "thread/start" })
        let config = try #require(start["params"]?["config"])
        #expect(config["features.shell_tool"] == false)
        #expect(config["features.unified_exec"] == false)
        #expect(config["web_search"] == "disabled")
        // A program of the user's would get every answer and could show it outside the notch.
        #expect(config["notify"] == [])
        // The user's own servers stay out: their actions would skip Nocthly's approvals.
        #expect(config["mcp_servers"]?["files"] == ["enabled": false])
        let server = config["mcp_servers"]?["nocthly"]
        #expect(server?["command"]?.stringValue == FakeCLI.bridge.path)
        #expect(server?["env"]?[BridgeListener.tokenVariable] == "test-token-123")
        #expect(server?["default_tools_approval_mode"] == "approve")
        #expect(server?["tool_timeout_sec"]?.intValue ?? 0 > 600)
        #expect(!start.jsonString.contains("SECRET"))
        #expect(start["params"]?["ephemeral"] == nil)
    }

    @Test func whatNobodyContinuesIsNotSaved() async throws {
        let fake = try fake("codex-turn.txt")
        var request = FakeCLI.request()
        request.keepsSession = false
        _ = try await collect(backend(fake).stream(request))
        let start = try #require(try fake.recorded("input", "codex").first { $0["method"] == "thread/start" })
        #expect(start["params"]?["ephemeral"] == true)
    }

    @Test func refusesCommandsFilesAndSignInRequests() async throws {
        // The transcript itself checks each answer.
        let fake = try fake("codex-approvals.txt")
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events.text == "I cannot do that.")
        #expect(events.last == .completed(.endTurn))
    }

    @Test func aLostThreadStartsAgainWithTheHistory() async throws {
        let fake = try fake("codex-lost-thread.txt")
        var request = FakeCLI.request(session: "gone")
        request.messages = [
            .user("My name is Ana."),
            ChatMessage(role: .assistant, parts: [.text("Hi.")], model: ModelRef(backend: .codexCLI, model: "")),
            .user("What is my name?"),
        ]
        let events = try await collect(backend(fake).stream(request))
        #expect(events == [.session(id: "thr_2"), .completed(.endTurn)])
        let turn = try #require(try fake.recorded("input", "codex").first { $0["method"] == "turn/start" })
        #expect(turn["params"]?["input"]?[0]?["text"]?.stringValue?.contains("My name is Ana.") == true)
    }

    @Test func aCommandThatRunsAnywayEndsTheTurn() async throws {
        let fake = try fake("codex-command.txt")
        await #expect(throws: AgentError.self) { try await collect(backend(fake).stream(FakeCLI.request())) }
        #expect(try await eventually { try fake.recorded("signal", "codex") == ["SIGTERM"] })
    }

    @Test func signedOut() async throws {
        let fake = try fake("codex-signed-out.txt", start: [])
        #expect(await backend(fake).availability() == .needsLogin(command: "codex login"))
        await #expect(throws: AgentError.unauthorized(.codexCLI)) {
            try await collect(backend(fake).stream(FakeCLI.request()))
        }
    }

    @Test func aFailedTurnIsExplained() async throws {
        let limited = try fake("codex-failed.txt")
        // It lasts for hours: trying again in a moment, by the app or the person, would only fail again.
        await #expect(throws: AgentError.unavailable("You have hit your usage limit.")) {
            try await collect(backend(limited).stream(FakeCLI.request()))
        }
        let crashed = try fake("codex-crash.txt")
        await #expect(throws: AgentError.processFailed(exitCode: 101, message: "error: could not open •••")) {
            try await collect(backend(crashed).stream(FakeCLI.request()))
        }
    }

    @Test func errorsAreClassified() {
        func error(_ info: JSONValue) -> AgentError {
            CodexTurnMapper.error(["message": "m", "codexErrorInfo": info])
        }
        #expect(error("unauthorized") == .unauthorized(.codexCLI))
        #expect(error("serverOverloaded") == .overloaded)
        #expect(error(["httpConnectionFailed": ["httpStatusCode": 401]]) == .unauthorized(.codexCLI))
        #expect(error(["httpConnectionFailed": ["httpStatusCode": nil]]) == .network("m"))
        #expect(error("contextWindowExceeded") == .unavailable("m"))
        #expect(error(nil) == .unavailable("m"))
    }

    @Test func cancellingInterruptsTheTurn() async throws {
        let fake = try fake("codex-hang.txt")
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let stream = backend(fake).stream(FakeCLI.request())
        let consumer = Task {
            for try await event in stream where event == .textDelta("Thinking") { signal.yield() }
        }
        for await _ in started { break }
        consumer.cancel()
        _ = await consumer.result
        #expect(try await eventually {
            try fake.recorded("input", "codex").contains { $0["method"] == "turn/interrupt" }
        })
    }

    @Test func aSlowStartIsFineAndASilentOneIsNot() async throws {
        let slow = try fake("codex-lost-thread.txt", start: ["slow.inc", "codex-start.inc"])
        #expect(try await collect(backend(slow).stream(FakeCLI.request(session: "gone"))).last == .completed(.endTurn))

        let silent = try fake("silent.txt", start: [])
        let backend = backend(silent, startTimeout: .milliseconds(50))
        guard case .unavailable = await backend.availability() else {
            Issue.record("a program that says nothing is not ready")
            return
        }
    }

    @Test func readyAndModels() async throws {
        let fake = try FakeCLI()
        try fake.install("codex", transcripts: [["codex-initialize.inc", "codex-models.txt"], ["codex-start.inc"]])
        let models = try await backend(fake).models()
        #expect(models.map(\.ref.model) == ["", "gpt-5.6", "gpt-5.6-mini"])
        #expect(models.map(\.supportsImages) == [true, true, false])
        #expect(await backend(fake).availability() == .ready(detail: "Plus"))
    }
}
