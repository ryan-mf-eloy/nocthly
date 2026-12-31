import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct OpenAIBackendTests {
    private let plain = AgentRequest(model: "", system: "", messages: [.user("Oi")])

    private func run(_ fixture: String) async throws -> CollectedEvents {
        let transport = ScriptedTransport(.stream(try APIFixture.data("openai/\(fixture).sse")))
        return try await collectEvents(OpenAIBackend(secrets: testSecrets, transport: transport).stream(plain))
    }

    @Test func streamsText() async throws {
        let answer = try await run("text")
        #expect(answer.text == "Olá! Tudo certo.")
        #expect(answer.stop == .endTurn)
        #expect(answer.usage == TokenUsage(input: 120, output: 48))
    }

    @Test func streamsToolCalls() async throws {
        let one = try await run("tool")
        #expect(one.events.contains(.toolCallStarted(id: "call_01", name: "notes_search")))
        #expect(one.calls == [ToolCall(id: "call_01", name: "notes_search", arguments: ["query": "orçamento"])])
        #expect(one.stop == .toolUse)
        let two = try await run("parallel_tools")
        #expect(two.calls.map(\.id) == ["call_01", "call_02"])
        #expect(two.stop == .toolUse)
    }

    @Test func returnsReasoningBeforeItsCall() async throws {
        let message = try await run("tool").message(from: .openAIAPI)
        let result = ChatMessage(role: .tool, parts: [.toolResult(.text("nada", callID: "call_01"))])
        let body = OpenAIResponses.body(for: AgentRequest(model: "", system: "Breve.", messages: [.user("Oi"), message, result]))
        #expect(body["input"] == [
            ["role": "user", "content": [["type": "input_text", "text": "Oi"]]],
            ["type": "reasoning", "id": "rs_0", "encrypted_content": "gAAAAAB0", "summary": [["type": "summary_text", "text": "**Finding notes**"]]],
            ["role": "assistant", "content": "Vou procurar.", "phase": "commentary"],
            ["type": "function_call", "call_id": "call_01", "name": "notes_search", "arguments": "{\"query\":\"orçamento\"}"],
            ["type": "function_call_output", "call_id": "call_01", "output": "nada"],
        ])
        #expect(body["instructions"] == "Breve.")
        #expect(body["store"] == false)
        #expect(body["include"] == ["reasoning.encrypted_content"])
    }

    @Test func joinsReasoningSummaries() async throws {
        let answer = try await run("reasoning")
        let live = answer.events.compactMap { if case .reasoningDelta(let text) = $0 { text } else { nil } }.joined()
        #expect(live == "First.\n\nSecond.")
        #expect(answer.message(from: .openAIAPI).parts.first.map { if case .reasoning(let text, _) = $0 { text } else { "" } } == "First.\n\nSecond.")
    }

    @Test func separatesTwoMessagesOfOneAnswer() async throws {
        #expect(try await run("two_messages").text == "Um momento.\n\nPronto.")
    }

    @Test func reportsErrorsInTheMiddle() async throws {
        let failed = try await run("error_midstream")
        #expect(failed.text == "Começo da ")
        #expect(failed.error == .overloaded)
        #expect(try await run("error_event").error == .rateLimited(retryAfter: nil))
    }

    @Test func reportsRefusalAndLengthLimit() async throws {
        let refusal = try await run("refusal")
        #expect(refusal.stop == .refusal)
        #expect(refusal.text == "I can't help with that.")
        #expect(try await run("content_filter").stop == .refusal)
        #expect(try await run("max_tokens").stop == .maxTokens)
    }

    @Test func sendsImagesAndLeavesOutInterruptedReasoning() {
        let image = ImageAttachment(data: Data([1, 2, 3]), mimeType: "image/jpeg")
        let own = ModelRef(backend: .openAIAPI, model: "")
        let messages: [ChatMessage] = [
            .user("Veja", images: [image]),
            ChatMessage(role: .assistant, parts: [.reasoning(text: "", signature: "{\"type\":\"reasoning\",\"id\":\"rs_1\"}")], model: own),
            ChatMessage(role: .assistant, parts: [.toolCall(ToolCall(id: "c", name: "screen_capture", arguments: [:]))], model: own),
            ChatMessage(role: .tool, parts: [.toolResult(ToolResult(callID: "c", content: [.image(image)], isError: false))]),
        ]
        let input = OpenAIResponses.body(for: AgentRequest(model: "gpt-4.1", system: "", messages: messages))["input"]
        let item: JSONValue = ["type": "input_image", "image_url": "data:image/jpeg;base64,AQID"]
        #expect(input == [
            ["role": "user", "content": [item, ["type": "input_text", "text": "Veja"]]],
            ["type": "function_call", "call_id": "c", "name": "screen_capture", "arguments": "{}"],
            ["type": "function_call_output", "call_id": "c", "output": [item]],
        ])
    }

    @Test func sendsAWholePDF() {
        let pdf = FileAttachment(name: "Contrato.pdf", kind: .document, mimeType: "application/pdf")
        var request = AgentRequest(model: "", system: "", messages: [.user("Resuma", files: [pdf])])
        request.originals = [pdf.id: Data([1, 2, 3])]
        #expect(OpenAIResponses.body(for: request)["input"] == [["role": "user", "content": [
            ["type": "input_file", "filename": "Contrato.pdf", "file_data": "data:application/pdf;base64,AQID"], ["type": "input_text", "text": "Resuma"],
        ]]])
    }

    @Test func triesAgainWithoutReasoningOnABadRequest() async throws {
        let transport = ScriptedTransport(
            .json(["error": ["message": "Your organization must be verified to generate reasoning summaries.", "code": "unsupported_value"]], status: 400),
            .stream(try APIFixture.data("openai/text.sse"))
        )
        let answer = try await collectEvents(OpenAIBackend(secrets: testSecrets, transport: transport).stream(plain))
        #expect(answer.stop == .endTurn)
        #expect(try transport.body(0)["reasoning"] == ["summary": "auto"])
        #expect(try transport.body(1)["reasoning"] == nil)
        #expect(transport.requests[0].headers["authorization"] == "Bearer sk-oai-secret")
    }

    @Test(arguments: [
        (401, "invalid_api_key", AgentError.unauthorized(.openAIAPI)), (429, "rate_limit_exceeded", .rateLimited(retryAfter: 1.5)),
        (429, "credit_balance_exhausted", .unavailable("m")), (429, "project_spend_limit_exceeded", .unavailable("m")),
        (404, "model_not_found", .unavailable("m")), (503, "server_is_overloaded", .overloaded), (500, "", .overloaded),
        (400, "content_policy_violation", .unavailable("m")),
    ])
    func mapsErrors(status: Int, code: String, expected: AgentError) async throws {
        let transport = ScriptedTransport(.json(["error": ["message": "m", "code": .string(code)]], status: status, headers: ["Retry-After-Ms": "1500", "Retry-After": "2"]))
        #expect(try await collectEvents(OpenAIBackend(secrets: testSecrets, transport: transport).stream(plain)).error == expected)
        #expect(transport.requests.count == 1)
    }

    @Test func listsOnlyChatModels() async throws {
        let transport = ScriptedTransport(.json(try APIFixture.json("openai/models.json")))
        let models = try await OpenAIBackend(secrets: testSecrets, transport: transport).models()
        #expect(models.map(\.ref.model) == ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6-luna", "gpt-6.2-astra", "gpt-5.5", "gpt-4.1"])
        #expect(models.map(\.name).prefix(3) == ["GPT-6.3 Astra", "GPT-6.2 Sol", "GPT-6 Luna"])
        #expect(models.map(\.isPrevious) == [false, false, false, true, true, true])
    }

    @Test func aModelLeavesTheListOnTheDayItShutsDown() throws {
        func ids(_ day: String) throws -> [String] {
            let now = try Date(day + "T12:00:00Z", strategy: .iso8601)
            return OpenAIResponses.models(["data": [
                ["id": "gpt-4.1", "shutdown_date": "2027-01-14"], ["id": "gpt-4o", "shutdown_date": "2027-01-14T00:00:00Z"],
                ["id": "gpt-6-luna", "shutdown_date": nil],
            ]], now: now).map(\.ref.model)
        }
        #expect(try ids("2027-01-13") == ["gpt-6-luna", "gpt-4.1", "gpt-4o"])
        #expect(try ids("2027-01-14") == ["gpt-6-luna"])
    }
}
