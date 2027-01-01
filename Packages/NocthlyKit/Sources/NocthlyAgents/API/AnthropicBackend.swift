import Foundation
import NocthlyCore

/// Claude through the Messages API, with the user's own key.
public struct AnthropicBackend: AgentBackend {
    public static let defaultModel = "claude-opus-5-6"
    public static let lightModel = "claude-haiku-5-5"

    public let id = BackendID.anthropicAPI
    public let runsToolLoop = false
    private let client: ProviderClient
    private let baseURL: URL
    /// What the service last said about its models, by id.
    private let listed = MutexBox<[String: ModelInfo]>([:])

    public init(
        secrets: any SecretStore, transport: any HTTPTransport,
        baseURL: URL = URL(string: "https://api.anthropic.com")!
    ) {
        client = ProviderClient(backend: .anthropicAPI, secrets: secrets, transport: transport)
        self.baseURL = baseURL
    }

    public func availability() async -> BackendAvailability { client.availability() }

    /// The account's models. Falls back to the built-in list when the service cannot be reached.
    public func models() async throws -> [ModelInfo] {
        do {
            var models: [(id: String, info: ModelInfo)] = []
            var after: String?
            for _ in 0..<5 {
                var query = ["limit": "100"]
                query["after_id"] = after
                let page = try await client.json(
                    HTTPTransportRequest(url: providerURL(baseURL, "v1/models", query: query), headers: try headers()),
                    mapping: AnthropicMessages.error
                )
                models += (page["data"]?.arrayValue ?? []).compactMap(AnthropicMessages.model).map { ($0.ref.model, $0) }
                guard page["has_more"]?.boolValue == true, let last = page["last_id"]?.stringValue else { break }
                after = last
            }
            guard !models.isEmpty else { return ModelCatalog.anthropic.offlineModels }
            listed.withLock { all in for (id, info) in models { all[id] = info } }
            return ModelCatalog.anthropic.arranged(models)
        } catch let error as AgentError where error.isTransient {
            return ModelCatalog.anthropic.offlineModels
        }
    }

    /// The level to send for the one the person chose, or nil to leave it to the service.
    private func effort(for request: AgentRequest) async -> ReasoningEffort? {
        guard let wish = request.effort else { return nil }
        let model = request.model.isEmpty ? Self.defaultModel : request.model
        func known() -> ModelInfo? { listed.withLock { $0[model] } ?? ModelCatalog.anthropic.info(model) }
        // The level of a model newer than this version of Nocthly was chosen from a list nobody asked for yet.
        if known() == nil { _ = try? await models() }
        return known()?.effort(closestTo: wish)
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        .agentEvents { emit in
            let effort = await effort(for: request)
            var emitted = false
            func attempt(replaysReasoning: Bool) async throws {
                let body = AnthropicMessages.body(for: request, effort: effort, replaysReasoning: replaysReasoning)
                try await client.stream(
                    HTTPTransportRequest(
                        method: "POST", url: providerURL(baseURL, "v1/messages"),
                        headers: try headers(betas: AnthropicMessages.betas(for: body)),
                        body: Data(body.jsonString.utf8), idleTimeout: 300
                    ),
                    decoder: AnthropicStreamDecoder(), mapping: AnthropicMessages.error
                ) { event in
                    emitted = true
                    emit(event)
                }
            }
            do {
                try await attempt(replaysReasoning: true)
            } catch AgentError.invalidResponse where !emitted && AnthropicMessages.hasReasoning(request) {
                // Reasoning from another account or an edited conversation is refused. The answer matters more.
                try await attempt(replaysReasoning: false)
            }
        }
    }

    private func headers(betas: [String] = []) throws -> [String: String] {
        var headers = [
            "x-api-key": try client.key(), "anthropic-version": "2026-10-21", "content-type": "application/json",
        ]
        if !betas.isEmpty { headers["anthropic-beta"] = betas.joined(separator: ",") }
        return headers
    }
}

/// Mapping between Nocthly's types and the Messages API.
enum AnthropicMessages {
    /// Marks a reasoning part that holds a whole content block to send back as it came: redacted thinking and
    /// the hand-over to a fallback model. Real signatures are base64, so they never contain a colon.
    static let blockPrefix = "block:"

    // MARK: Request

    /// - Parameter effort: a level the model accepts. Nil sends none.
    static func body(for request: AgentRequest, effort: ReasoningEffort? = nil, replaysReasoning: Bool = true) -> JSONValue {
        let model = request.model.isEmpty ? AnthropicBackend.defaultModel : request.model
        var body: [String: JSONValue] = [
            "model": .string(model),
            "max_tokens": .int(min(max(request.outputLimit(thinking: effort), 1), 128_000)),
            "messages": .array(messages(request.messages, originals: request.originals, replaysReasoning: replaysReasoning)),
            "stream": true,
            // Caches the longest prefix seen before: the tools, the system prompt and the earlier messages.
            "cache_control": ["type": "ephemeral"],
        ]
        if !request.system.isEmpty { body["system"] = .string(request.system) }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map { tool in
                [
                    "name": .string(tool.name), "description": .string(tool.description),
                    "input_schema": tool.portableSchema, "eager_input_streaming": true,
                ]
            })
        }
        if thinksAdaptively(model) {
            var thinking: [String: JSONValue] = ["type": "adaptive", "display": "summarized"]
            // Since version 5, reasoning is only valid after the exact messages that led to it. Trimming the
            // history breaks that, and the default answer would be an error.
            if !model.hasPrefix("claude-opus-4"), !model.hasPrefix("claude-sonnet-4") {
                thinking["block_binding"] = ["prefix_mismatch_behavior": "drop_block"]
            }
            body["thinking"] = .object(thinking)
        }
        if let effort { body["output_config"] = ["effort": .string(effort.rawValue)] }
        if modelID(model, isAnyOf: modelsWithFallback) { body["fallbacks"] = "default" }
        return .object(body)
    }

    /// Betas follow from the body, so the two cannot drift apart.
    static func betas(for body: JSONValue) -> [String] {
        var betas: [String] = []
        if body["thinking"]?["block_binding"] != nil { betas.append("thinking-binding-controls-2026-08-01") }
        let hasFallbackBlock = (body["messages"]?.arrayValue ?? []).contains { message in
            (message["content"]?.arrayValue ?? []).contains { $0["type"] == "fallback" }
        }
        if body["fallbacks"] != nil || hasFallbackBlock { betas.append("server-side-fallback-2026-07-01") }
        return betas
    }

    /// Models whose declined requests Anthropic can answer with another model.
    private static let modelsWithFallback = [
        "claude-opus-5-6", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-6", "claude-sonnet-5-5",
        "claude-fable-5-2", "claude-fable-5-1",
    ]

    private static func thinksAdaptively(_ model: String) -> Bool {
        ![
            "claude-2", "claude-3", "claude-haiku-4", "claude-sonnet-4-5", "claude-opus-4-5", "claude-opus-4-1",
            "claude-opus-4-0", "claude-sonnet-4-0", "claude-opus-4-20", "claude-sonnet-4-20",
        ].contains(where: model.hasPrefix)
    }

    static func hasReasoning(_ request: AgentRequest) -> Bool {
        request.messages.contains { message in
            message.model?.backend == .anthropicAPI && message.parts.contains { if case .reasoning = $0 { true } else { false } }
        }
    }

    static func messages(_ messages: [ChatMessage], originals: [UUID: Data] = [:], replaysReasoning: Bool) -> [JSONValue] {
        var turns: [(role: String, content: [JSONValue])] = []
        for message in messages {
            let content = message.role == .assistant
                ? assistantContent(message, replaysReasoning: replaysReasoning)
                : message.parts.compactMap { userBlock($0, originals) }
            guard !content.isEmpty else { continue }
            let role = message.role == .assistant ? "assistant" : "user"
            if turns.last?.role == role {
                turns[turns.count - 1].content += content
            } else {
                turns.append((role, content))
            }
        }
        return turns.map { ["role": .string($0.role), "content": .array($0.content)] }
    }

    private static func assistantContent(_ message: ChatMessage, replaysReasoning: Bool) -> [JSONValue] {
        let isOwn = message.model?.backend == .anthropicAPI
        // What came before a hand-over to a fallback model keeps only its text.
        let handOver = message.parts.lastIndex { part in
            if case .reasoning(_, let signature) = part, let block = opaqueBlock(signature) { block["type"] == "fallback" } else { false }
        }
        return message.parts.enumerated().compactMap { index, part -> JSONValue? in
            let isBeforeHandOver = handOver.map { index < $0 } ?? false
            switch part {
            case .text(let text):
                return text.isEmpty ? nil : ["type": "text", "text": .string(text)]
            case .reasoning(let text, let signature):
                guard isOwn, replaysReasoning, !isBeforeHandOver, let signature else { return nil }
                return opaqueBlock(signature) ?? ["type": "thinking", "thinking": .string(text), "signature": .string(signature)]
            case .toolCall(let call):
                guard !isBeforeHandOver else { return nil }
                return [
                    "type": "tool_use", "id": .string(callID(call.id)), "name": .string(call.name),
                    "input": call.arguments.objectValue.map(JSONValue.object) ?? [:],
                ]
            case .image, .file, .reference, .toolResult:
                return nil
            }
        }
    }

    private static func opaqueBlock(_ signature: String?) -> JSONValue? {
        guard let signature, signature.hasPrefix(blockPrefix) else { return nil }
        return try? JSONValue(parsing: String(signature.dropFirst(blockPrefix.count)))
    }

    private static func userBlock(_ part: MessagePart, _ originals: [UUID: Data]) -> JSONValue? {
        switch part {
        case .text(let text):
            return text.isEmpty ? nil : ["type": "text", "text": .string(text)]
        case .image(let image):
            return imageBlock(image)
        case .file(let file):
            guard let data = originals[file.id] else { return ["type": "text", "text": .string(file.mention)] }
            return [
                "type": "document", "title": .string(String(file.name.prefix(200))),
                "source": ["type": "base64", "media_type": .string(file.mimeType), "data": .string(data.base64EncodedString())],
            ]
        case .toolResult(let result):
            var content: [JSONValue] = []
            for item in result.content {
                switch item {
                case .image(let image): content.append(imageBlock(image))
                case .text, .link:
                    let text = item.plainText
                    if !text.isEmpty { content.append(["type": "text", "text": .string(text)]) }
                }
            }
            var block: [String: JSONValue] = [
                "type": "tool_result", "tool_use_id": .string(callID(result.callID)), "content": .array(content),
            ]
            if result.isError { block["is_error"] = true }
            return .object(block)
        case .reference, .reasoning, .toolCall:
            return nil
        }
    }

    private static func imageBlock(_ image: ImageAttachment) -> JSONValue {
        [
            "type": "image",
            "source": [
                "type": "base64", "media_type": .string(image.mimeType), "data": .string(image.data.base64EncodedString()),
            ],
        ]
    }

    /// Calls made by another provider earlier in the conversation may have ids Claude does not accept.
    private static func callID(_ id: String) -> String {
        String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" })
    }

    // MARK: Answers

    static func model(_ item: JSONValue) -> ModelInfo? {
        guard let id = item["id"]?.stringValue, item["lifecycle"]?.stringValue != "retired" else { return nil }
        let known = ModelCatalog.anthropic[id], capabilities = item["capabilities"]
        return ModelInfo(
            ref: ModelRef(backend: .anthropicAPI, model: id), name: item["display_name"]?.stringValue ?? known?.name ?? id,
            detail: known?.strength?.text, supportsImages: capabilities?["image_input"]?["supported"]?.boolValue ?? true,
            efforts: efforts(capabilities?["effort"]) ?? known?.efforts ?? [], defaultEffort: known?.defaultEffort,
            isPrevious: known?.isPrevious == true || item["lifecycle"]?.stringValue == "deprecated"
        )
    }

    /// Nil when the list does not say.
    private static func efforts(_ capability: JSONValue?) -> [ReasoningEffort]? {
        guard let supported = capability?["supported"]?.boolValue else { return nil }
        return supported ? ReasoningEffort.known.filter { capability?[$0.rawValue]?["supported"]?.boolValue == true } : []
    }

    static func error(_ failure: ProviderFailure) -> AgentError {
        error(
            type: failure.error?["type"]?.stringValue, code: failure.error?["details"]?["error_code"]?.stringValue,
            status: failure.status, message: failure.message, retryAfter: failure.retryAfter
        )
    }

    static func error(type: String?, code: String?, status: Int?, message: String, retryAfter: TimeInterval?) -> AgentError {
        if code == "enforced_spend_limit_reached" { return .unavailable(message) }
        switch (type, status) {
        case ("authentication_error", _), (_, 401): return .unauthorized(.anthropicAPI)
        case ("rate_limit_error", _), (_, 429): return .rateLimited(retryAfter: retryAfter)
        case ("billing_error", _), ("permission_error", _), ("not_found_error", _), (_, 402), (_, 403), (_, 404):
            return .unavailable(message)
        case ("overloaded_error", _), ("api_error", _), ("timeout_error", _): return .overloaded
        case (_, let status?) where status >= 500: return .overloaded
        default: return .invalidResponse(message)
        }
    }
}

struct AnthropicStreamDecoder: ProviderStreamDecoder {
    private enum Block {
        case text
        case thinking(text: String, signature: String)
        case toolUse(id: String, name: String, json: String)
        case opaque(JSONValue)
    }

    private(set) var isFinished = false
    private var blocks: [Int: Block] = [:]
    private var usage = TokenUsage()
    private var stopReason: String?
    /// Everything after the first finished tool call waits here: a hand-over to a fallback model cancels those calls.
    private var held: [AgentEvent] = []

    mutating func consume(_ event: ServerSentEvent) throws -> [AgentEvent] {
        guard let data = try? JSONValue(parsing: event.data) else {
            throw AgentError.unreadable
        }
        switch data["type"]?.stringValue ?? event.event {
        case "message_start":
            read(usage: data["message"]?["usage"])
            return []
        case "content_block_start":
            return start(data["index"]?.intValue ?? 0, block: data["content_block"] ?? .null)
        case "content_block_delta":
            return delta(data["index"]?.intValue ?? 0, data["delta"] ?? .null)
        case "content_block_stop":
            return stop(data["index"]?.intValue ?? 0)
        case "message_delta":
            stopReason = data["delta"]?["stop_reason"]?.stringValue ?? stopReason
            read(usage: data["usage"])
            return []
        case "message_stop":
            return try finish()
        case "error":
            let error = data["error"]
            throw AnthropicMessages.error(
                type: error?["type"]?.stringValue, code: error?["details"]?["error_code"]?.stringValue, status: nil,
                message: error?["message"]?.stringValue ?? "", retryAfter: nil
            )
        default:
            return []
        }
    }

    private mutating func start(_ index: Int, block: JSONValue) -> [AgentEvent] {
        switch block["type"]?.stringValue {
        case "text":
            blocks[index] = .text
            let text = block["text"]?.stringValue ?? ""
            return text.isEmpty ? [] : emit(.textDelta(text))
        case "thinking":
            blocks[index] = .thinking(text: block["thinking"]?.stringValue ?? "", signature: block["signature"]?.stringValue ?? "")
            return []
        case "tool_use":
            let id = block["id"]?.stringValue ?? UUID().uuidString, name = block["name"]?.stringValue ?? ""
            let input = block["input"]?.objectValue ?? [:]
            blocks[index] = .toolUse(id: id, name: name, json: input.isEmpty ? "" : JSONValue.object(input).jsonString)
            return emit(.toolCallStarted(id: id, name: name))
        case "redacted_thinking":
            blocks[index] = .opaque(block)
            return []
        case "fallback":
            blocks[index] = .opaque(block)
            held.removeAll { if case .toolCall = $0 { true } else { false } }
            return []
        default:
            return []
        }
    }

    private mutating func delta(_ index: Int, _ delta: JSONValue) -> [AgentEvent] {
        switch (delta["type"]?.stringValue, blocks[index]) {
        case ("text_delta", _):
            return emit(.textDelta(delta["text"]?.stringValue ?? ""))
        case ("thinking_delta", .thinking(let text, let signature)?):
            let more = delta["thinking"]?.stringValue ?? ""
            blocks[index] = .thinking(text: text + more, signature: signature)
            return more.isEmpty ? [] : emit(.reasoningDelta(more))
        case ("signature_delta", .thinking(let text, let signature)?):
            blocks[index] = .thinking(text: text, signature: signature + (delta["signature"]?.stringValue ?? ""))
            return []
        case ("input_json_delta", .toolUse(let id, let name, let json)?):
            blocks[index] = .toolUse(id: id, name: name, json: json + (delta["partial_json"]?.stringValue ?? ""))
            return []
        default:
            return []
        }
    }

    private mutating func stop(_ index: Int) -> [AgentEvent] {
        switch blocks.removeValue(forKey: index) {
        case .thinking(let text, let signature)?:
            return emit(.reasoning(text: text, signature: signature.isEmpty ? nil : signature))
        case .toolUse(let id, let name, let json)?:
            held.append(.toolCall(ToolCall(id: id, name: name, arguments: ToolArguments.parse(json))))
            return []
        case .opaque(let block)?:
            return emit(.reasoning(text: "", signature: AnthropicMessages.blockPrefix + block.jsonString))
        case .text?, nil:
            return []
        }
    }

    private mutating func emit(_ event: AgentEvent) -> [AgentEvent] {
        if held.isEmpty { return [event] }
        held.append(event)
        return []
    }

    private mutating func finish() throws -> [AgentEvent] {
        isFinished = true
        let reason: StopReason
        switch stopReason {
        case "tool_use": reason = .toolUse
        case "max_tokens", "model_context_window_exceeded", "server_timeout": reason = .maxTokens
        case "refusal": reason = .refusal
        case "schema_enforcement_failed": throw AgentError.unreadable
        default: reason = .endTurn
        }
        // The last tool call may come without its own stop event.
        if reason == .toolUse {
            for index in blocks.keys.sorted() {
                let events = stop(index)
                held += events
            }
        }
        defer { held.removeAll() }
        return held + [.usage(usage), .completed(reason)]
    }

    private mutating func read(usage value: JSONValue?) {
        guard let value else { return }
        let input = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].compactMap { value[$0]?.intValue }
        if !input.isEmpty { usage.input = max(usage.input, input.reduce(0, +)) }
        if let output = value["output_tokens"]?.intValue { usage.output = output }
    }
}

extension ToolContent {
    /// The text a model reads for this item. Empty for images.
    var plainText: String { ToolResult(callID: "", content: [self]).text }
}
