import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct AnthropicBackendTests {
    private func run(_ fixture: String, _ request: AgentRequest = .init(model: "", system: "", messages: [.user("Oi")])) async throws -> CollectedEvents {
        let transport = ScriptedTransport(.stream(try APIFixture.data("anthropic/\(fixture).sse")))
        return try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(request))
    }

    @Test func streamsText() async throws {
        let answer = try await run("text")
        #expect(answer.text == "Olá! Tudo certo. 👋")
        #expect(answer.stop == .endTurn)
        #expect(answer.usage == TokenUsage(input: 1225, output: 42))
        #expect(answer.error == nil)
    }

    @Test func streamsReasoningThenAToolCall() async throws {
        let answer = try await run("tool")
        #expect(answer.events.contains(.reasoning(text: "The person wants notes.", signature: "EqQBCgIYAhIM")))
        #expect(answer.events.contains(.toolCallStarted(id: "toolu_01", name: "notes_search")))
        #expect(answer.calls == [ToolCall(id: "toolu_01", name: "notes_search", arguments: ["query": "orçamento"])])
        #expect(answer.stop == .toolUse)
    }

    @Test func streamsParallelToolCalls() async throws {
        let answer = try await run("parallel_tools")
        #expect(answer.calls.map(\.id) == ["toolu_01", "toolu_02", "toolu_03"])
        #expect(answer.calls.map(\.arguments) == [["query": "a"], [:], ["id": "x"]])
        #expect(answer.stop == .toolUse)
    }

    @Test func returnsReasoningExactlyAsReceived() async throws {
        let message = try await run("reasoning").message(from: .anthropicAPI)
        let body = AnthropicMessages.body(for: AgentRequest(model: "", system: "", messages: [.user("Oi"), message, .user("E agora?")]))
        #expect(body["messages"]?[1]?["content"] == [
            ["type": "thinking", "thinking": "First, second.", "signature": "EsigFULL"],
            ["type": "redacted_thinking", "data": "EredactedDATA"],
            ["type": "thinking", "thinking": "", "signature": "EsigEMPTY"],
            ["type": "text", "text": "42"],
        ])
    }

    @Test func dropsReasoningOfOtherProviders() async throws {
        var message = try await run("reasoning").message(from: .anthropicAPI)
        message.model = ModelRef(backend: .openAIAPI, model: "gpt-6.3-astra")
        let content = AnthropicMessages.messages([.user("Oi"), message], replaysReasoning: true)[1]["content"]
        #expect(content == [["type": "text", "text": "42"]])
    }

    @Test func reportsAnErrorInTheMiddle() async throws {
        let answer = try await run("error_midstream")
        #expect(answer.text == "Começo da ")
        #expect(answer.error == .overloaded)
        #expect(answer.stop == nil)
    }

    @Test func reportsAnInterruptedStream() async throws {
        let answer = try await run("cut")
        #expect(answer.text == "Metade")
        guard case .network = answer.error else { Issue.record("Expected a network error, got \(String(describing: answer.error))"); return }
    }

    @Test func reportsRefusalAndLengthLimit() async throws {
        #expect(try await run("refusal").stop == .refusal)
        let cut = try await run("max_tokens")
        #expect(cut.stop == .maxTokens)
        #expect(cut.text == "Uma resposta que")
        #expect(cut.calls.isEmpty)
    }

    @Test func aHandOverToAnotherModelCancelsEarlierCalls() async throws {
        let answer = try await run("fallback")
        #expect(answer.calls.map(\.id) == ["toolu_live"])
        #expect(answer.text == "Vou ver isso agora.")

        let message = answer.message(from: .anthropicAPI)
        let body = AnthropicMessages.body(for: AgentRequest(model: "claude-opus-4-8", system: "", messages: [.user("Oi"), message]))
        let content = try #require(body["messages"]?[1]?["content"]?.arrayValue)
        #expect(content.map { $0["type"]?.stringValue } == ["text", "fallback", "text", "tool_use"])
        #expect(content[1]["to"]?["model"] == "claude-opus-4-8")
        #expect(AnthropicMessages.betas(for: body).contains("server-side-fallback-2026-07-01"))
    }

    @Test func keepsArgumentsThatAreNotJSONForAnErrorResult() async throws {
        let answer = try await run("invalid_arguments")
        #expect(answer.calls.first?.arguments == ["INVALID_JSON": "{\"query\": "])
    }

    @Test func buildsARequestWithImagesToolsAndResults() async throws {
        let image = ImageAttachment(data: Data([1, 2, 3]), mimeType: "image/png")
        let messages: [ChatMessage] = [
            .user("O que é isso?", images: [image]),
            ChatMessage(role: .assistant, parts: [.text(""), .toolCall(ToolCall(id: "call.1", name: "a", arguments: ["x": 1])), .toolCall(ToolCall(id: "call_2", name: "b", arguments: [:]))]),
            ChatMessage(role: .tool, parts: [
                .toolResult(ToolResult(callID: "call.1", content: [.text("um"), .image(image), .link(url: "https://a.b", title: "T")])),
                .toolResult(.text("falhou", callID: "call_2", isError: true)),
            ]),
            .user("Continue"),
        ]
        let transport = ScriptedTransport(.stream(try APIFixture.data("anthropic/text.sse")))
        let request = AgentRequest(model: "claude-opus-5-6", system: "Seja breve.", messages: messages, tools: [testTool("a")], maxOutputTokens: 500)
        _ = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(request))

        let sent = try #require(transport.requests.first)
        #expect(sent.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(sent.headers["x-api-key"] == "sk-ant-secret")
        #expect(sent.headers["anthropic-version"] == "2026-10-21")
        #expect(sent.headers["anthropic-beta"] == "thinking-binding-controls-2026-08-01,server-side-fallback-2026-07-01")

        let body = try transport.body()
        #expect(body["model"] == "claude-opus-5-6")
        #expect(body["max_tokens"] == 500)
        #expect(body["system"] == "Seja breve.")
        #expect(body["stream"] == true)
        #expect(body["thinking"]?["type"] == "adaptive")
        #expect(body["fallbacks"] == "default")
        #expect(body["temperature"] == nil)
        #expect(body["tools"] == [[
            "name": "a", "description": "Does a", "input_schema": ["type": "object", "properties": [:]], "eager_input_streaming": true,
        ]])
        let imageBlock: JSONValue = ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": "AQID"]]
        #expect(body["messages"] == [
            ["role": "user", "content": [imageBlock, ["type": "text", "text": "O que é isso?"]]],
            ["role": "assistant", "content": [
                ["type": "tool_use", "id": "call_1", "name": "a", "input": ["x": 1]], ["type": "tool_use", "id": "call_2", "name": "b", "input": [:]],
            ]],
            ["role": "user", "content": [
                ["type": "tool_result", "tool_use_id": "call_1", "content": [["type": "text", "text": "um"], imageBlock, ["type": "text", "text": "T: https://a.b"]]],
                ["type": "tool_result", "tool_use_id": "call_2", "content": [["type": "text", "text": "falhou"]], "is_error": true],
                ["type": "text", "text": "Continue"],
            ]],
        ])
    }

    @Test func sendsAWholePDF() {
        let pdf = FileAttachment(name: "Contrato.pdf", kind: .document, mimeType: "application/pdf"), other = FileAttachment(name: "a.zip", kind: .document, mimeType: "x")
        var request = AgentRequest(model: "", system: "", messages: [.user("Resuma", files: [pdf, other])])
        request.originals = [pdf.id: Data([1, 2, 3])]
        #expect(AnthropicMessages.body(for: request)["messages"] == [["role": "user", "content": [
            ["type": "document", "title": "Contrato.pdf", "source": ["type": "base64", "media_type": "application/pdf", "data": "AQID"]],
            ["type": "text", "text": "[file: a.zip]"], ["type": "text", "text": "Resuma"],
        ]]])
    }

    @Test func leavesOutWhatOlderAndSmallerModelsRefuse() {
        func body(_ model: String) -> JSONValue { AnthropicMessages.body(for: AgentRequest(model: model, system: "", messages: [.user("Oi")])) }
        #expect(body("claude-haiku-4-5")["thinking"] == nil)
        #expect(body("claude-haiku-4-5")["output_config"] == nil)
        #expect(body("claude-opus-4-8")["thinking"] == ["type": "adaptive", "display": "summarized"])
        #expect(body("claude-haiku-5-5")["fallbacks"] == nil)
        #expect(body("claude-haiku-5-5")["thinking"]?["block_binding"] != nil)
        #expect(AnthropicMessages.betas(for: body("claude-opus-4-8")).isEmpty)
    }

    @Test func triesAgainWithoutReasoningWhenItIsRefused() async throws {
        let previous = try await run("reasoning").message(from: .anthropicAPI)
        let transport = ScriptedTransport(
            .json(["type": "error", "error": ["type": "invalid_request_error", "message": "Invalid `signature` in `thinking` block"]], status: 400),
            .stream(try APIFixture.data("anthropic/text.sse"))
        )
        let request = AgentRequest(model: "", system: "", messages: [.user("Oi"), previous, .user("E?")])
        let answer = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(request))
        #expect(answer.stop == .endTurn)
        #expect(try transport.body(0).jsonString.contains("EsigFULL"))
        #expect(try !transport.body(1).jsonString.contains("Esig"))
    }

    @Test(arguments: [
        (401, "authentication_error", AgentError.unauthorized(.anthropicAPI)), (403, "permission_error", .unavailable("m")),
        (404, "not_found_error", .unavailable("m")), (429, "rate_limit_error", .rateLimited(retryAfter: 12)),
        (400, "invalid_request_error", .invalidResponse("m")), (500, "api_error", .overloaded), (529, "overloaded_error", .overloaded),
    ])
    func mapsErrors(status: Int, type: String, expected: AgentError) async throws {
        let transport = ScriptedTransport(.json(
            ["type": "error", "error": ["type": .string(type), "message": "m"]], status: status, headers: ["Retry-After": "12"]
        ))
        let answer = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(.init(model: "", system: "", messages: [.user("Oi")])))
        #expect(answer.error == expected)
    }

    @Test func aSpendLimitIsNotARateLimit() {
        let failure = ProviderFailure(status: 429, body: [
            "error": ["type": "rate_limit_error", "message": "Limit", "details": ["error_code": "enforced_spend_limit_reached"]],
        ])
        #expect(AnthropicMessages.error(failure) == .unavailable("Limit"))
    }

    @Test func neverRepeatsTheKeyInAnError() async throws {
        let transport = ScriptedTransport(.json(["error": ["type": "invalid_request_error", "message": "Bad key sk-ant-secret"]], status: 400))
        let answer = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(.init(model: "", system: "", messages: [.user("Oi")])))
        #expect(answer.error == .invalidResponse("Bad key •••"))
        #expect(!String(describing: transport.requests[0]).contains("sk-ant"))
        #expect(!String(reflecting: transport.requests[0]).contains("sk-ant"))
        var dumped = ""
        dump(transport.requests[0], to: &dumped)
        #expect(!dumped.contains("sk-ant"))
    }

    @Test func needsAKey() async throws {
        let backend = AnthropicBackend(secrets: InMemorySecretStore(["anthropicAPI": "  "]), transport: ScriptedTransport())
        #expect(await backend.availability() == .needsKey)
        #expect(try await collectEvents(backend.stream(.init(model: "", system: "", messages: []))).error == .missingKey(.anthropicAPI))
        await #expect(throws: AgentError.missingKey(.anthropicAPI)) { try await backend.models() }
        #expect(await AnthropicBackend(secrets: testSecrets, transport: ScriptedTransport()).availability() == .ready(detail: nil))
    }

    @Test func listsModels() async throws {
        let transport = ScriptedTransport(.json(try APIFixture.json("anthropic/models.json")))
        let models = try await AnthropicBackend(secrets: testSecrets, transport: transport).models()
        #expect(models.map(\.ref.model) == [
            "claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6",
            "claude-opus-5-5", "claude-opus-4-6", "claude-opus-4-5-20251101", "claude-haiku-4-5-20251001", "claude-text-1",
        ])
        #expect(models.filter { !$0.isPrevious }.map(\.name) == ["Claude Fable 5.2", "Claude Opus 5.6", "Claude Sonnet 5.6"])
        #expect(transport.requests[0].url.absoluteString == "https://api.anthropic.com/v1/models?limit=100")
    }

    @Test func listsBuiltInModelsWhenTheServiceIsDown() async throws {
        let down = ScriptedTransport(.json(["error": ["type": "api_error", "message": "m"]], status: 500))
        let models = try await AnthropicBackend(secrets: testSecrets, transport: down).models()
        #expect(models.first { $0.ref.model == AnthropicBackend.defaultModel }?.efforts == [.low, .medium, .high, .xhigh, .max])
        #expect(models.map(\.isPrevious) == [false, false, false, false, true])
        let refused = ScriptedTransport(.json(["error": ["type": "authentication_error", "message": "m"]], status: 401))
        await #expect(throws: AgentError.unauthorized(.anthropicAPI)) {
            try await AnthropicBackend(secrets: testSecrets, transport: refused).models()
        }
    }
}
