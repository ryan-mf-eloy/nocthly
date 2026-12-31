import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

@Suite struct ModelCatalogTests {
    private func arranged(_ catalog: ModelCatalog, _ ids: String...) -> [(String, Bool)] {
        catalog.arranged(ids.map { id in
            (id, catalog.info(id) ?? ModelInfo(ref: ModelRef(backend: catalog.backend, model: id), name: id))
        }).map { ($0.ref.model, $0.isPrevious) }
    }

    @Test func aNewerModelTakesThePlaceOfTheOneInItsFamily() {
        let models = arranged(.anthropic, "claude-opus-5-6", "claude-sonnet-5-6", "claude-opus-5-7")
        #expect(models.map(\.0) == ["claude-opus-5-7", "claude-sonnet-5-6", "claude-opus-5-6"])
        #expect(models.map(\.1) == [false, false, true])
        // A preview does not retire what it is a preview of.
        let previews = arranged(.gemini, "gemini-4-carbon", "gemini-5-carbon-preview")
        #expect(previews.map(\.1) == [false, false])
    }

    @Test func aFamilyNobodyKnowsYetGoesByItsGeneration() {
        let models = arranged(.openAI, "gpt-6.3-astra", "gpt-5.4-nano", "gpt-7-orion", "gpt-6.3-vega", "gpt-6.2-sol")
        #expect(models.map(\.0) == ["gpt-7-orion", "gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.3-vega", "gpt-5.4-nano"])
        #expect(models.map(\.1) == [false, false, false, false, true])
    }

    @Test func aDatedCopyIsTheSameModel() {
        #expect(ModelCatalog.anthropic["claude-opus-4-5-20251101"]?.name == "Claude Opus 4.5")
        #expect(ModelCatalog.openAI["gpt-6-luna-2026-04-02"]?.name == "GPT-6 Luna")
        #expect(ModelCatalog.openAI["gpt-6-luna-mini"] == nil)
    }

    @Test(arguments: [ModelCatalog.anthropic, .openAI, .gemini])
    func theListForWhenTheServiceIsDownIsComplete(catalog: ModelCatalog) {
        let models = catalog.offlineModels
        #expect(models.count == catalog.offline.count)
        #expect(models.allSatisfy { !$0.efforts.isEmpty && $0.defaultEffort != nil })
        #expect(models.allSatisfy { ($0.detail == nil) == $0.isPrevious })
        #expect(models.allSatisfy { $0.ref.backend == catalog.backend })
    }
}

/// What each service with a key is sent for automatic, a level the model has, one it does not have and a model
/// nobody knows.
@Suite struct ReasoningEffortRequestTests {
    private func request(_ model: String, _ effort: ReasoningEffort?, limit: Int = 32_000) -> AgentRequest {
        AgentRequest(model: model, system: "", messages: [.user("Oi")], maxOutputTokens: limit, effort: effort)
    }

    private func anthropic(_ model: String, _ effort: ReasoningEffort?, limit: Int = 32_000) async throws -> JSONValue {
        let transport = ScriptedTransport(.stream(try APIFixture.data("anthropic/text.sse")))
        _ = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(request(model, effort, limit: limit)))
        return try transport.body()
    }

    @Test func anthropicGetsAnAcceptedLevel() async throws {
        for model in ["", "claude-opus-5-6", "claude-sonnet-5", "claude-haiku-5-5", "claude-fable-5-2"] {
            #expect(try await anthropic(model, nil)["output_config"] == nil)
        }
        #expect(try await anthropic("", .low)["output_config"] == ["effort": "low"])
        #expect(try await anthropic("claude-opus-5-6", .max)["output_config"] == ["effort": "max"])
        #expect(try await anthropic("claude-opus-4-6", .xhigh)["output_config"] == ["effort": "high"])
        #expect(try await anthropic("claude-opus-5-6", .off)["output_config"] == ["effort": "low"])
        #expect(try await anthropic("claude-haiku-4-5-20251001", .high)["output_config"] == nil)
        // A level from another service or a later version.
        #expect(try await anthropic("claude-opus-5-6", ReasoningEffort(rawValue: "ultra"))["output_config"] == ["effort": "medium"])
    }

    @Test func theHeaviestLevelsGetMoreRoom() async throws {
        #expect(try await anthropic("claude-opus-5-6", .xhigh)["max_tokens"] == 64_000)
        #expect(try await anthropic("claude-opus-5-6", .max, limit: 100_000)["max_tokens"] == 100_000)
        #expect(try await anthropic("claude-opus-5-6", .high)["max_tokens"] == 32_000)
        // Only the level that is really sent counts.
        #expect(try await anthropic("claude-opus-4-6", .xhigh)["max_tokens"] == 32_000)
        #expect(OpenAIResponses.body(for: request("gpt-6.3-astra", .max))["max_output_tokens"] == 64_000)
        #expect(OpenAIResponses.body(for: request("gpt-6.3-astra", nil))["max_output_tokens"] == 32_000)
        #expect(GeminiInteractions.body(for: request("gemini-4-neon", .xhigh))["generation_config"]?["max_output_tokens"] == 64_000)
    }

    @Test func anthropicsListDecidesOverWhatNocthlyKnows() async throws {
        func level(_ capability: JSONValue, _ model: String, _ wish: ReasoningEffort) async throws -> JSONValue? {
            let list: JSONValue = ["data": [["id": .string(model), "display_name": "M", "capabilities": ["effort": capability]]]]
            let transport = ScriptedTransport(.json(list), .stream(try APIFixture.data("anthropic/text.sse")))
            let backend = AnthropicBackend(secrets: testSecrets, transport: transport)
            if ModelCatalog.anthropic[model] != nil { _ = try await backend.models() }
            _ = try await collectEvents(backend.stream(request(model, wish)))
            return try transport.body(1)["output_config"]
        }
        let lowAndMedium: JSONValue = ["supported": true, "low": ["supported": true], "medium": ["supported": true], "high": ["supported": false], "xhigh": nil]
        #expect(try await level(lowAndMedium, "claude-opus-5-6", .max) == ["effort": "medium"])
        // One newer than this version of Nocthly: its list is read when the person chose a level for it.
        #expect(try await level(lowAndMedium, "claude-opus-6", .max) == ["effort": "medium"])
        #expect(try await level(["supported": false], "claude-opus-6", .max) == nil)
    }

    @Test func aModelNobodyKnowsGetsNoLevel() async throws {
        let transport = ScriptedTransport(
            .json(["error": ["type": "api_error", "message": "m"]], status: 500), .stream(try APIFixture.data("anthropic/text.sse"))
        )
        let answer = try await collectEvents(AnthropicBackend(secrets: testSecrets, transport: transport).stream(request("claude-nova-9", .high)))
        #expect(answer.stop == .endTurn)
        #expect(try transport.body(1)["output_config"] == nil)
        #expect(OpenAIResponses.body(for: request("gpt-9", .high))["reasoning"] == ["summary": "auto"])
        #expect(GeminiInteractions.body(for: request("gemini-9", .high))["generation_config"]?["thinking_level"] == nil)
    }

    @Test func openAIGetsAnAcceptedLevel() {
        func reasoning(_ model: String, _ effort: ReasoningEffort?) -> JSONValue? { OpenAIResponses.body(for: request(model, effort))["reasoning"] }
        #expect(reasoning("gpt-6.3-astra", nil) == ["summary": "auto"])
        #expect(reasoning("", .high) == ["effort": "high", "summary": "auto"])
        #expect(reasoning("gpt-6-luna", .off) == ["effort": "none", "summary": "auto"])
        #expect(reasoning("gpt-6.3-astra", .off) == ["effort": "low", "summary": "auto"])
        #expect(reasoning("gpt-5.5", .max) == ["effort": "xhigh", "summary": "auto"])
        #expect(reasoning("gpt-4.1", .high) == nil)
    }

    @Test func openAIsSecondTryKeepsTheLevel() async throws {
        let transport = ScriptedTransport(
            .json(["error": ["message": "Your organization must be verified to generate reasoning summaries.", "code": "unsupported_value"]], status: 400),
            .stream(try APIFixture.data("openai/text.sse"))
        )
        let answer = try await collectEvents(OpenAIBackend(secrets: testSecrets, transport: transport).stream(request("", .high)))
        #expect(answer.stop == .endTurn)
        #expect(try transport.body(0)["reasoning"] == ["effort": "high", "summary": "auto"])
        #expect(try transport.body(1)["reasoning"] == ["effort": "high"])
    }

    @Test func geminiGetsAnAcceptedLevel() {
        func level(_ model: String, _ effort: ReasoningEffort?) -> JSONValue? {
            GeminiInteractions.body(for: request(model, effort))["generation_config"]?["thinking_level"]
        }
        #expect(level("gemini-helium", nil) == nil)
        #expect(level("", .minimal) == "minimal")
        #expect(level("gemini-4-carbon", .max) == "high")
        #expect(level("gemini-4-carbon", .minimal) == "low")
        #expect(level("gemini-3-pro-preview", .medium) == "low")
    }

    @Test func listsHaveTheLevelsAndTheDefault() async throws {
        func models(_ file: String, _ backend: (ScriptedTransport) -> any AgentBackend) async throws -> [String: ModelInfo] {
            let list = try await backend(ScriptedTransport(.json(try APIFixture.json(file)))).models()
            return Dictionary(list.map { ($0.ref.model, $0) }, uniquingKeysWith: { first, _ in first })
        }
        let claude = try await models("anthropic/models.json") { AnthropicBackend(secrets: testSecrets, transport: $0) }
        #expect(claude["claude-opus-5-6"]?.efforts == [.low, .medium, .high, .xhigh, .max])
        #expect(claude["claude-opus-5-6"]?.defaultEffort == .medium)
        #expect(claude["claude-opus-5-6"]?.detail == L("para trabalho complexo", "for complex work"))
        #expect(claude["claude-opus-4-6"]?.efforts == [.low, .medium, .high, .max])
        #expect(claude["claude-haiku-4-5-20251001"]?.efforts == [])
        #expect(claude["claude-text-1"]?.efforts == [])
        #expect(claude["claude-text-1"]?.supportsImages == false)

        let gpt = try await models("openai/models.json") { OpenAIBackend(secrets: testSecrets, transport: $0) }
        #expect(gpt["gpt-6-luna"]?.efforts == [.off, .low, .medium, .high, .xhigh, .max])
        #expect(gpt["gpt-6.3-astra"]?.defaultEffort == .medium)
        #expect(gpt["gpt-4.1"]?.efforts == [])

        let gemini = try await models("gemini/models.json") { GeminiBackend(secrets: testSecrets, transport: $0) }
        #expect(gemini["gemini-helium"]?.efforts == [.minimal, .low, .medium, .high, .xhigh])
        #expect(gemini["gemini-4-carbon"]?.defaultEffort == .medium)
        #expect(gemini["gemini-experimental"]?.efforts == [])
        #expect(gemini["gemini-experimental"]?.detail == nil)
    }
}
