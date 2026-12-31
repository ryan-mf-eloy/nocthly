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
        try fake.install("codex", transcripts: [
            ["codex-initialize.inc", "codex-config.inc", "codex-model-list.inc"], ["codex-start.inc"],
        ])
        let models = try await backend(fake).models()
        #expect(models.map(\.ref.model) == ["", "gpt-6.3-astra", "gpt-6-luna", "gpt-6.2-astra", "gpt-5.5"])
        #expect(models.map(\.name).suffix(4) == ["GPT-6.3 Astra", "GPT-6 Luna", "GPT-6.2 Astra", "GPT-5.5"])
        #expect(models.map(\.isPrevious) == [false, false, false, true, true])
        #expect(models.map(\.supportsImages) == [true, true, false, true, true])
        // "ultra" and "persistent" would also change what Codex does.
        let all: [ReasoningEffort] = [.low, .medium, .high, .xhigh, .max]
        #expect(models.map(\.efforts) == [all, all, all, all, [.low, .medium, .high, .xhigh]])
        #expect(models.map(\.defaultEffort) == [.low, .low, .medium, .low, .medium])
        #expect(models.first?.detail == "GPT-6.3 Astra")
        #expect(await backend(fake).availability() == .ready(detail: "Plus"))
    }

    @Test func thePersonsOwnCodexDecidesTheDefaults() async throws {
        let fake = try fake("codex-model-list.inc", start: ["codex-initialize.inc", "codex-config-own.inc"])
        let models = try await backend(fake).models()
        #expect(models.first?.detail == "GPT-6 Luna")
        #expect(models.map(\.defaultEffort) == [.high, .high, .high, .high, .high])
    }

    @Test func withoutAListOnlyTheAccountsDefaultIsOffered() async throws {
        let fake = try fake("codex-no-list.inc", start: ["codex-initialize.inc", "codex-config.inc"])
        let models = try await backend(fake).models()
        #expect(models.map(\.ref.model) == [""])
        #expect(models.map(\.efforts) == [[]])
    }

    /// What a turn sends as its level. The transcript fails when Codex is asked for something else.
    private func sentEffort(
        _ wish: ReasoningEffort?, _ steps: String..., model: String = "gpt-6.3-astra", session: String? = nil
    ) async throws -> JSONValue? {
        let fake = try fake("codex-short-turn.txt", start: ["codex-start.inc"] + steps)
        var request = FakeCLI.request(session: session, model: model)
        request.effort = wish
        #expect(try await collect(backend(fake).stream(request)).last == .completed(.endTurn))
        return try #require(try fake.recorded("input", "codex").first { $0["method"] == "turn/start" })["params"]?["effort"]
    }

    @Test func sendsALevelTheModelHas() async throws {
        let new = "codex-new-thread.inc", list = "codex-model-list.inc", config = "codex-config.inc"
        #expect(try await sentEffort(.high, config, new, list) == "high")
        #expect(try await sentEffort(.max, config, new, list, model: "gpt-5.5") == "xhigh")
        #expect(try await sentEffort(.off, config, new, list) == "low")
        #expect(try await sentEffort(.high, config, new, list, model: "gpt-9-nova") == nil)
        #expect(try await sentEffort(.high, config, new, "codex-no-list.inc") == nil)
        // The account's default is the model Codex says the thread has.
        #expect(try await sentEffort(.max, config, new, list, model: "") == "max")
    }

    @Test func goingBackToAutomaticUndoesTheLevelOfTheThread() async throws {
        let resumed = "codex-resumed-thread.inc", list = "codex-model-list.inc"
        #expect(try await sentEffort(nil, "codex-config.inc", resumed, list, session: "thr_1") == "low")
        #expect(try await sentEffort(nil, "codex-config-own.inc", resumed, list, session: "thr_1") == "high")
        #expect(try await sentEffort(nil, "codex-config-ultra.inc", resumed, list, session: "thr_1") == "low")
        // A new thread has nothing to undo, except a level that makes Codex do more than think.
        #expect(try await sentEffort(nil, "codex-config-own.inc", "codex-new-thread.inc") == nil)
        #expect(try await sentEffort(nil, "codex-config-ultra.inc", "codex-new-thread.inc", list) == "low")
    }
}
