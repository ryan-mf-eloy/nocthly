import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents

@Suite("Antigravity backend")
struct CLIAntigravityTests {
    private func backend(_ fake: FakeCLI) -> AntigravityBackend {
        AntigravityBackend(runtime: fake.runtime, bridge: FakeCLI.bridge)
    }

    private func fake(_ transcripts: [String]..., status: String? = nil) throws -> FakeCLI {
        let fake = try FakeCLI()
        try fake.install("agy", status: status, transcripts: transcripts)
        return fake
    }

    @Test func replaysAWholeTurnAndDecidesPermissions() async throws {
        // The transcript itself checks that the tool is allowed once and the command is refused.
        let fake = try fake(["agy-start.inc", "agy-turn.txt"])
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events == [
            .session(id: "sess_1"),
            .reasoningDelta("Looking up"), .textDelta("Let me check."),
            .toolCallStarted(id: "call_1", name: "search_notes"),
            .toolCall(ToolCall(id: "call_1", name: "search_notes", arguments: ["query": "launch"])),
            .toolResult(ToolResult(callID: "call_1", content: [.text("Launch on Friday")], structured: ["count": 1])),
            .textDelta("\n\nIt is on "), .textDelta("Friday."),
            .completed(.endTurn),
        ])
    }

    @Test func startsLockedDown() async throws {
        let fake = try fake(["agy-start.inc", "agy-turn.txt"])
        _ = try await collect(backend(fake).stream(FakeCLI.request()))
        let arguments = try #require(try fake.recorded("arguments", "agy").first?.arrayValue).compactMap(\.stringValue)
        #expect(arguments.first == "--settings" && arguments.last == "acp")
        #expect(!arguments.joined().contains("test-token-123"))
        let settings = try JSONValue(parsing: arguments[1])
        #expect(settings["toolPermission"] == "strict")
        #expect(settings["permissions"]?["deny"]?.arrayValue?.contains("command(*)") == true)

        let session = try #require(try fake.recorded("input", "agy").first { $0["method"] == "session/new" })
        let variables = session["params"]?["mcpServers"]?[0]?["env"]?.arrayValue ?? []
        #expect(variables.contains(["name": .string(BridgeListener.tokenVariable), "value": "test-token-123"]))
        let environment = try #require(try fake.recorded("environment", "agy").first?.objectValue)
        #expect(!environment.keys.contains { $0.hasSuffix("API_KEY") })
    }

    @Test func neverRunsWithoutItsLimits() async throws {
        let fake = try fake(["no-settings-flag.txt"], ["agy-start-plain.inc", "agy-plain-turn.txt"])
        do {
            _ = try await collect(backend(fake).stream(FakeCLI.request()))
            Issue.record("a version that ignores the limits must not answer")
        } catch AgentError.unavailable(let reason) {
            #expect(reason.contains("Antigravity") && !reason.contains("flag"))
        }
        #expect(throws: (any Error).self) { try fake.recorded("arguments", "agy", run: "2") }

        // Any other failure at the start keeps its own explanation, and is not tried again either.
        let broken = try self.fake(["claude-crash.txt"], ["agy-start-plain.inc", "agy-plain-turn.txt"])
        guard case .unavailable = await backend(broken).availability() else { Issue.record("it crashed"); return }
        #expect(throws: (any Error).self) { try broken.recorded("arguments", "agy", run: "2") }
    }

    @Test func anAgentWithoutASystemPromptGetsTheInstructionsInTheMessage() async throws {
        let fake = try fake(["agy-start-plain.inc", "agy-plain-turn.txt"])
        let events = try await collect(backend(fake).stream(FakeCLI.request()))
        #expect(events == [
            .session(id: "sess_1"), .textDelta("Hello"), .usage(TokenUsage(input: 10, output: 5)), .completed(.endTurn),
        ])
        let prompt = try #require(try fake.recorded("input", "agy").first { $0["method"] == "session/prompt" })
        let text = try #require(prompt["params"]?["prompt"]?[0]?["text"]?.stringValue)
        #expect(text == "<instructions>\nBe brief.\n</instructions>\n\nWhen is the launch?")
    }

    @Test func aLostSessionStartsAgain() async throws {
        let fake = try fake(["agy-start.inc", "agy-lost-session.txt"])
        let events = try await collect(backend(fake).stream(FakeCLI.request(session: "gone")))
        #expect(events == [.session(id: "sess_2"), .completed(.maxTokens)])
    }

    @Test func willNotRunInAModeThatApprovesByItself() async throws {
        let fake = try fake(["agy-start.inc", "agy-only-auto.txt"])
        await #expect(throws: AgentError.self) { try await collect(backend(fake).stream(FakeCLI.request())) }
        #expect(try !fake.recorded("input", "agy").contains { $0["method"] == "session/prompt" })
    }

    @Test func anActionNobodyApprovedEndsTheTurn() async throws {
        let fake = try fake(["agy-start.inc", "agy-rogue.txt"])
        await #expect(throws: AgentError.self) { try await collect(backend(fake).stream(FakeCLI.request())) }
        #expect(try await eventually { try fake.recorded("signal", "agy") == ["SIGTERM"] })
    }

    @Test func aCrashIsExplained() async throws {
        let fake = try fake(["agy-start.inc", "agy-crash.txt"])
        await #expect(throws: AgentError.processFailed(exitCode: 2, message: "panic: runtime error: index out of range")) {
            try await collect(backend(fake).stream(FakeCLI.request()))
        }
    }

    @Test func cancellingTellsTheAgent() async throws {
        let fake = try fake(["agy-start.inc", "agy-hang.txt"])
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let stream = backend(fake).stream(FakeCLI.request())
        let consumer = Task {
            for try await event in stream where event == .textDelta("Thinking") { signal.yield() }
        }
        for await _ in started { break }
        consumer.cancel()
        _ = await consumer.result
        #expect(try await eventually {
            try fake.recorded("input", "agy").contains { $0["method"] == "session/cancel" }
        })
    }

    @Test func signInStates() async throws {
        let signedOut = try fake(["agy-start.inc", "agy-status-out.txt"])
        #expect(await backend(signedOut).availability() == .needsLogin(command: "agy login"))
        let signedIn = try fake(["agy-start.inc", "agy-status-in.txt"])
        #expect(await backend(signedIn).availability() == .ready(detail: "Google AI Pro"))
        // Versions that cannot say over the protocol are asked on the command line.
        let older = try fake(["agy-start-plain.inc"], status: "= 1")
        #expect(await backend(older).availability() == .needsLogin(command: "agy login"))

        let refused = try fake(["agy-start.inc", "agy-signed-out.txt"])
        await #expect(throws: AgentError.unauthorized(.antigravityCLI)) {
            try await collect(backend(refused).stream(FakeCLI.request()))
        }
    }

    @Test func anUnknownProtocolVersionIsRefused() async throws {
        let fake = try fake(["agy-start-v2.inc"])
        guard case .unavailable = await backend(fake).availability() else {
            Issue.record("version 2 is not supported")
            return
        }
    }

    @Test func listsModelsFromTheSessionOptions() async throws {
        let fake = try fake(["agy-start.inc", "agy-models.txt"])
        let models = try await backend(fake).models()
        #expect(models.map(\.ref.model) == ["", "gemini-4-carbon", "gemini-helium", "claude-sonnet-5-5", "orchestrator", "gemini-4-hydrogen"])
        #expect(models.map(\.isPrevious) == [false, false, false, false, false, true])
        // Each one was put in use to see its levels. One the plan does not have is skipped, not the ones after it.
        let four: [ReasoningEffort] = [.low, .medium, .high, .xhigh]
        #expect(models.map(\.efforts) == [four, [.low, .medium, .high], four, [], [], four])
        #expect(models.map(\.defaultEffort) == [.high, .medium, .high, nil, nil, .medium])
        #expect(models.first?.detail == "Gemini Helium")
        #expect(models.last?.name == "Gemini Hydrogen")
    }

    @Test func aSlowAgentStillListsItsModels() async throws {
        let fake = try fake(["agy-start.inc", "agy-models-slow.txt"])
        let backend = AntigravityBackend(
            runtime: fake.runtime, bridge: { _ in FakeCLI.bridge }, startTimeout: .seconds(45), levelsLimit: .milliseconds(300)
        )
        let models = try await backend.models()
        #expect(models.count == 6)
        #expect(models.filter { !$0.efforts.isEmpty }.map(\.ref.model) == ["", "gemini-helium"])
    }

    /// The transcript itself checks what is sent for a level, and fails when anything else is.
    private func turn(
        _ wish: ReasoningEffort?, _ steps: String..., model: String = "", session: String? = nil
    ) async throws {
        let fake = try fake(["agy-start.inc"] + steps + ["agy-short-prompt.txt"])
        var request = FakeCLI.request(session: session, model: model)
        request.effort = wish
        #expect(try await collect(backend(fake).stream(request)).last == .completed(.endTurn), "\(steps)")
    }

    @Test func setsALevelTheModelHasInTheAppsOwnWords() async throws {
        let new = "agy-new-session.inc"
        try await turn(nil, new)
        try await turn(.high, new)
        try await turn(.xhigh, new, "agy-think-extra.inc")
        try await turn(.max, new, "agy-think-extra.inc")
        // The levels are those of the model that was just chosen.
        try await turn(.max, new, "agy-pick-carbon.inc", "agy-carbon-high.inc", model: "gemini-4-carbon")
        // A level it refuses in the end does not cost the answer.
        try await turn(.low, new, "agy-think-refused.inc")
    }

    @Test func goingBackToAutomaticUndoesTheLevelOfTheSession() async throws {
        try await turn(.medium, "agy-resumed-session.inc", "agy-think-medium.inc", session: "sess_1")
        // Antigravity says what the default is when a session starts.
        let fake = try fake(
            ["agy-start.inc", "agy-new-session.inc", "agy-short-prompt.txt"],
            ["agy-start.inc", "agy-resumed-session.inc", "agy-think-high.inc", "agy-short-prompt.txt"]
        )
        let backend = backend(fake)
        _ = try await collect(backend.stream(FakeCLI.request()))
        #expect(try await collect(backend.stream(FakeCLI.request(session: "sess_1"))).last == .completed(.endTurn))
        // Until it did, the level may be one the person set in Antigravity, so it stays.
        try await turn(nil, "agy-resumed-session.inc", session: "sess_1")
    }

    @Test func choosingALevelDoesNotSkipTheAskingMode() async throws {
        let fake = try fake(["agy-start.inc", "agy-partial-answer.txt"])
        var request = FakeCLI.request()
        request.effort = .low
        #expect(try await collect(backend(fake).stream(request)).last == .completed(.endTurn))
        let changes = try fake.recorded("input", "agy").filter { $0["method"] == "session/set_config_option" }
        #expect(changes.map { $0["params"]?["configId"] } == ["thought_level", "mode"])
    }
}

@Suite("What Antigravity may do")
struct ACPPermissionTests {
    private let options: JSONValue = [
        ["optionId": "yes", "kind": "allow_once"], ["optionId": "no", "kind": "reject_once"],
    ]

    private func answer(_ call: JSONValue, options: JSONValue? = nil) -> String? {
        var mapper = ACPTurnMapper(toolNames: ["search_notes"], home: "/Users/ana")
        return mapper.answer(["toolCall": call, "options": options ?? self.options])
    }

    @Test func allowsOnlyNocthlyTools() {
        #expect(answer(["toolCallId": "1", "name": "mcp_nocthly_search_notes", "kind": "other"]) == "yes")
        #expect(answer([
            "toolCallId": "1", "name": "call_mcp_tool",
            "rawInput": ["ServerName": "nocthly", "ToolName": "search_notes", "Arguments": [:]],
        ]) == "yes")
        #expect(answer(["toolCallId": "1", "name": "mcp_nocthly_unknown"]) == "no")
        #expect(answer(["toolCallId": "1", "name": "mcp_files_search_notes"]) == "no")
        #expect(answer([
            "toolCallId": "1", "name": "call_mcp_tool", "rawInput": ["ServerName": "files", "ToolName": "search_notes"],
        ]) == "no")
        #expect(answer(["toolCallId": "1", "name": "run_command", "kind": "execute"]) == "no")
    }

    @Test func aTitleCannotPassACommandOffAsATool() {
        #expect(answer(["toolCallId": "1", "title": "mcp_nocthly_search_notes", "kind": "execute"]) == "no")
        #expect(answer([
            "toolCallId": "1", "name": "run_command", "title": "mcp_nocthly_search_notes",
            "rawInput": ["ServerName": "nocthly", "ToolName": "search_notes"],
        ]) == "no")
    }

    @Test func readsOnlyTheToolDescriptions() {
        func read(_ paths: String...) -> String? {
            answer([
                "toolCallId": "1", "name": "view_file", "kind": "read",
                "locations": .array(paths.map { ["path": .string($0)] }),
            ])
        }
        let folder = "/Users/ana/.gemini/antigravity-cli/mcp/nocthly"
        #expect(read("\(folder)/search_notes.json") == "yes")
        #expect(read("\(folder)/../../../secrets") == "no")
        #expect(read("\(folder)/a.json", "/Users/ana/.ssh/id_rsa") == "no")
        #expect(read("\(folder)-other/a.json") == "no")
        #expect(read() == "no")
    }

    @Test func cancelsWhenThereIsNoWayToRefuse() {
        #expect(answer(
            ["toolCallId": "1", "name": "run_command", "kind": "execute"],
            options: [["optionId": "yes", "kind": "allow_once"]]
        ) == nil)
    }
}
