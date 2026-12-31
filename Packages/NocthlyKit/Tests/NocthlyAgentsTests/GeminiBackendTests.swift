import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct GeminiBackendTests {
    private let plain = AgentRequest(model: "", system: "", messages: [.user("Oi")])

    private func run(_ fixture: String) async throws -> CollectedEvents {
        let transport = ScriptedTransport(.stream(try APIFixture.data("gemini/\(fixture).sse")))
        return try await collectEvents(GeminiBackend(secrets: testSecrets, transport: transport).stream(plain))
    }

    @Test func streamsText() async throws {
        let answer = try await run("text")
        #expect(answer.text == "Olá! Tudo certo.")
        #expect(answer.stop == .endTurn)
        #expect(answer.usage == TokenUsage(input: 11, output: 335))
    }

    @Test func streamsToolCalls() async throws {
        let one = try await run("tool")
        #expect(one.events.contains(.toolCallStarted(id: "un6k8t18", name: "notes_search")))
        #expect(one.calls == [ToolCall(id: "un6k8t18", name: "notes_search", arguments: ["query": "orçamento"])])
        #expect(one.stop == .toolUse)
        let two = try await run("parallel_tools")
        #expect(two.calls.map(\.id) == ["aa1", "aa2"])
        #expect(two.calls.map(\.arguments) == [["query": "a"], [:]])
    }

    @Test func returnsStepsExactlyAsReceived() async throws {
        let message = try await run("parallel_tools").message(from: .geminiAPI)
        let results = ChatMessage(role: .tool, parts: [
            .toolResult(.text("um", callID: "aa1")), .toolResult(.text("falhou", callID: "aa2", isError: true)),
        ])
        let body = GeminiInteractions.body(for: AgentRequest(model: "", system: "Breve.", messages: [.user("Oi"), message, results], tools: [testTool("a")]))
        #expect(body["input"] == [
            ["type": "user_input", "content": [["type": "text", "text": "Oi"]]],
            ["type": "thought", "signature": "EpoGCpc"],
            ["type": "function_call", "id": "aa1", "name": "notes_search", "arguments": ["query": "a"], "signature": "EcallSIG"],
            ["type": "function_call", "id": "aa2", "name": "calendar_events", "arguments": [:]],
            ["type": "function_result", "call_id": "aa1", "name": "notes_search", "is_error": false, "result": [["type": "text", "text": "um"]]],
            ["type": "function_result", "call_id": "aa2", "name": "calendar_events", "is_error": true, "result": [["type": "text", "text": "falhou"]]],
        ])
        #expect(body["system_instruction"] == "Breve.")
        #expect(body["store"] == false)
        #expect(body["model"] == "gemini-helium")
        #expect(body["tools"]?[0]?["type"] == "function")
    }

    @Test func keepsEveryPieceOfAThought() async throws {
        let message = try await run("reasoning").message(from: .geminiAPI)
        guard case .reasoning(let text, let signature?)? = message.parts.first else { Issue.record("No reasoning"); return }
        #expect(text == "First. Second.")
        #expect(try JSONValue(parsing: signature) == [
            "type": "thought", "signature": "EpoGCpcGAXLI2nx/",
            "summary": [["type": "text", "text": "First. "], ["type": "text", "text": "Second."]],
        ])
    }

    @Test func reportsErrorRefusalAndLengthLimit() async throws {
        let failed = try await run("error_midstream")
        #expect(failed.text == "Começo da ")
        #expect(failed.error == .overloaded)
        #expect(try await run("refusal").stop == .refusal)
        #expect(try await run("max_tokens").stop == .maxTokens)
    }

    @Test func sendsWholeFilesByWhatTheyAre() {
        let files = [
            FileAttachment(name: "a.pdf", kind: .document, mimeType: "application/pdf"), FileAttachment(name: "a.mp3", kind: .audio, mimeType: "audio/mpeg"),
            FileAttachment(name: "a.mov", kind: .video, mimeType: "video/mov"),
        ]
        var request = AgentRequest(model: "", system: "", messages: [.user("Resuma", files: files)])
        request.originals = Dictionary(uniqueKeysWithValues: files.map { ($0.id, Data([1, 2, 3])) })
        #expect(GeminiInteractions.body(for: request)["input"] == [["type": "user_input", "content": [
            ["type": "document", "data": "AQID", "mime_type": "application/pdf"], ["type": "audio", "data": "AQID", "mime_type": "audio/mpeg"],
            ["type": "video", "data": "AQID", "mime_type": "video/mov"], ["type": "text", "text": "Resuma"],
        ]]])
    }

    @Test func sendsTheKeyInAHeaderOnly() async throws {
        let transport = ScriptedTransport(.stream(try APIFixture.data("gemini/text.sse")))
        _ = try await collectEvents(GeminiBackend(secrets: testSecrets, transport: transport).stream(plain))
        #expect(transport.requests[0].headers["x-goog-api-key"] == "AIza-secret")
        #expect(transport.requests[0].url.absoluteString == "https://generativelanguage.googleapis.com/v1beta/interactions?alt=sse")
    }

    @Test(arguments: [
        (401, ["code": "authentication", "message": "m"], AgentError.unauthorized(.geminiAPI)),
        (400, ["code": 400, "status": "INVALID_ARGUMENT", "message": "m", "details": [["reason": "API_KEY_INVALID"]]], .unauthorized(.geminiAPI)),
        (429, ["code": "rate_limit_exceeded", "message": "m"], .rateLimited(retryAfter: nil)),
        (429, ["code": "quota_exceeded", "message": "m"], .unavailable("m")),
        (404, ["code": "model_not_found", "message": "m"], .unavailable("m")),
        (503, ["code": "service_unavailable", "message": "m"], .overloaded), (400, ["code": "invalid_request", "message": "m"], .invalidResponse("m")),
    ] as [(Int, JSONValue, AgentError)])
    func mapsErrors(status: Int, error: JSONValue, expected: AgentError) async throws {
        let transport = ScriptedTransport(.json(["error": error], status: status))
        #expect(try await collectEvents(GeminiBackend(secrets: testSecrets, transport: transport).stream(plain)).error == expected)
    }

    @Test func listsOnlyChatModels() async throws {
        let transport = ScriptedTransport(.json(try APIFixture.json("gemini/models.json")))
        let models = try await GeminiBackend(secrets: testSecrets, transport: transport).models()
        #expect(models.map(\.ref.model) == [
            "gemini-4-carbon", "gemini-helium", "gemini-3.5-flash-lite", "gemini-experimental", "gemini-3.8-flash",
        ])
        #expect(models.map(\.isPrevious) == [false, false, false, false, true])
        #expect(models.map(\.name).prefix(2) == ["Gemini Carbon", "Gemini Helium"])
    }
}
