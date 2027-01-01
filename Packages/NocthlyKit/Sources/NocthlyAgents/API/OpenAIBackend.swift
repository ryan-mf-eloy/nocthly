import Foundation
import NocthlyCore

/// OpenAI through the Responses API, with the user's own key. Nothing is stored on their side.
public struct OpenAIBackend: AgentBackend {
    public static let defaultModel = "gpt-6.3-astra"
    public static let lightModel = "gpt-6-luna"

    public let id = BackendID.openAIAPI
    public let runsToolLoop = false
    private let client: ProviderClient
    private let baseURL: URL

    public init(
        secrets: any SecretStore, transport: any HTTPTransport,
        baseURL: URL = URL(string: "https://api.openai.com")!
    ) {
        client = ProviderClient(backend: .openAIAPI, secrets: secrets, transport: transport)
        self.baseURL = baseURL
    }

    public func availability() async -> BackendAvailability { client.availability() }

    /// The account's chat models. Falls back to the built-in list when the service cannot be reached.
    public func models() async throws -> [ModelInfo] {
        do {
            let list = try await client.json(
                HTTPTransportRequest(url: providerURL(baseURL, "v1/models"), headers: try headers()),
                mapping: OpenAIResponses.error
            )
            let models = OpenAIResponses.models(list)
            return models.isEmpty ? ModelCatalog.openAI.offlineModels : models
        } catch let error as AgentError where error.isTransient {
            return ModelCatalog.openAI.offlineModels
        }
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        .agentEvents { emit in
            var emitted = false
            func attempt(sharesReasoning: Bool) async throws {
                try await client.stream(
                    HTTPTransportRequest(
                        method: "POST", url: providerURL(baseURL, "v1/responses"), headers: try headers(),
                        body: Data(OpenAIResponses.body(for: request, sharesReasoning: sharesReasoning).jsonString.utf8),
                        idleTimeout: 300
                    ),
                    decoder: OpenAIStreamDecoder(), mapping: OpenAIResponses.error
                ) { event in
                    emitted = true
                    emit(event)
                }
            }
            do {
                try await attempt(sharesReasoning: true)
            } catch AgentError.invalidResponse where !emitted {
                // Reasoning summaries need a verified organisation, and encrypted reasoning from another one is
                // refused. The answer matters more than either.
                try await attempt(sharesReasoning: false)
            }
        }
    }

    private func headers() throws -> [String: String] {
        ["authorization": "Bearer \(try client.key())", "content-type": "application/json"]
    }
}

/// Mapping between Nocthly's types and the Responses API.
enum OpenAIResponses {
    // MARK: Request

    /// The level of reasoning goes in either way: it is the person's choice.
    /// - Parameter sharesReasoning: sends earlier reasoning back and asks for summaries of the new one.
    static func body(for request: AgentRequest, sharesReasoning: Bool = true) -> JSONValue {
        let model = request.model.isEmpty ? OpenAIBackend.defaultModel : request.model
        let reasons = isReasoningModel(model)
        let effort = request.effort.flatMap { ModelCatalog.openAI.info(model)?.effort(closestTo: $0) }
        let outputLimit = request.outputLimit(thinking: effort)
        var body: [String: JSONValue] = [
            "model": .string(model),
            "input": .array(request.messages.flatMap { items($0, originals: request.originals, reasons: reasons, sharesReasoning: sharesReasoning) }),
            "max_output_tokens": .int(min(max(outputLimit, 16), model.hasPrefix("gpt-4o") ? 16_384 : 128_000)),
            "store": false,
            "stream": true,
        ]
        if !request.system.isEmpty { body["instructions"] = .string(request.system) }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map { tool in
                [
                    "type": "function", "name": .string(tool.name), "description": .string(tool.description),
                    "parameters": tool.portableSchema, "strict": false,
                ]
            })
            body["parallel_tool_calls"] = true
        }
        if reasons {
            var reasoning: [String: JSONValue] = [:]
            if let effort { reasoning["effort"] = .string(effort.rawValue) }
            if sharesReasoning { reasoning["summary"] = "auto" }
            if !reasoning.isEmpty { body["reasoning"] = .object(reasoning) }
            body["include"] = ["reasoning.encrypted_content"]
        }
        return .object(body)
    }

    private static func isReasoningModel(_ model: String) -> Bool {
        !["gpt-3", "gpt-4", "chatgpt"].contains(where: model.hasPrefix)
    }

    private static func fileItem(_ file: FileAttachment, _ data: Data?) -> JSONValue {
        guard let data else { return ["type": "input_text", "text": .string(file.mention)] }
        return [
            "type": "input_file", "filename": .string(file.name),
            "file_data": .string("data:\(file.mimeType);base64,\(data.base64EncodedString())"),
        ]
    }

    private static func items(_ message: ChatMessage, originals: [UUID: Data], reasons: Bool, sharesReasoning: Bool) -> [JSONValue] {
        switch message.role {
        case .user:
            let content = message.parts.compactMap { part -> JSONValue? in
                switch part {
                case .text(let text): text.isEmpty ? nil : ["type": "input_text", "text": .string(text)]
                case .image(let image): imageItem(image)
                case .file(let file): fileItem(file, originals[file.id])
                case .reference, .reasoning, .toolCall, .toolResult: nil
                }
            }
            return content.isEmpty ? [] : [["role": "user", "content": .array(content)]]
        case .tool:
            return message.parts.compactMap { part in
                guard case .toolResult(let result) = part else { return nil }
                return ["type": "function_call_output", "call_id": .string(result.callID), "output": output(result)]
            }
        case .assistant:
            return assistantItems(message, reasons: reasons, sharesReasoning: sharesReasoning)
        }
    }

    private static func assistantItems(_ message: ChatMessage, reasons: Bool, sharesReasoning: Bool) -> [JSONValue] {
        let isOwn = message.model?.backend == .openAIAPI
        var items: [JSONValue] = []
        for part in message.parts {
            switch part {
            case .text(let text) where !text.isEmpty:
                var item: [String: JSONValue] = ["role": "assistant", "content": .string(text)]
                if reasons { item["phase"] = message.toolCalls.isEmpty ? "final_answer" : "commentary" }
                items.append(.object(item))
            case .reasoning(_, let signature):
                guard isOwn, reasons, sharesReasoning, let signature, let item = try? JSONValue(parsing: signature),
                      item["type"] == "reasoning" else { continue }
                items.append(item)
            case .toolCall(let call):
                items.append([
                    "type": "function_call", "call_id": .string(call.id), "name": .string(call.name),
                    "arguments": .string(call.arguments.jsonString),
                ])
            case .text, .image, .file, .reference, .toolResult:
                continue
            }
        }
        // Reasoning is refused without the item it led to, which is missing when an answer was interrupted.
        while items.last?["type"] == "reasoning" { items.removeLast() }
        return items
    }

    private static func output(_ result: ToolResult) -> JSONValue {
        let text = result.isError ? "Error: \(result.text)" : result.text
        let images = result.content.compactMap { if case .image(let image) = $0 { imageItem(image) } else { nil } }
        if images.isEmpty { return .string(text) }
        return .array((text.isEmpty ? [] : [["type": "input_text", "text": .string(text)]]) + images)
    }

    private static func imageItem(_ image: ImageAttachment) -> JSONValue {
        ["type": "input_image", "image_url": .string("data:\(image.mimeType);base64,\(image.data.base64EncodedString())")]
    }

    // MARK: Answers

    static func models(_ list: JSONValue, now: Date = Date()) -> [ModelInfo] {
        let excluded = [
            "audio", "realtime", "live", "transcribe", "tts", "image", "search", "instruct", "embedding", "moderation",
            "oss",
            // Only for organisations OpenAI approved.
            "cyber", "daybreak", "rosalind",
        ]
        return ModelCatalog.openAI.arranged((list["data"]?.arrayValue ?? []).compactMap { item in
            // Dated copies such as "gpt-6-luna-2026-04-02" only repeat the alias in the list.
            guard let id = item["id"]?.stringValue, id.hasPrefix("gpt-"), !id.hasPrefix("gpt-3"), id != "gpt-4",
                  !id.hasPrefix("gpt-4-"), !excluded.contains(where: id.contains), ModelCatalog.undated(id) == id,
                  shutdownDate(item["shutdown_date"]).map({ $0 > now }) ?? true else { return nil }
            return (id, ModelCatalog.openAI.info(id) ?? ModelInfo(ref: ModelRef(backend: .openAIAPI, model: id), name: displayName(id)))
        })
    }

    /// A day such as "2027-01-14", with or without a time after it. A number is a time in seconds.
    private static func shutdownDate(_ value: JSONValue?) -> Date? {
        if let seconds = value?.doubleValue { return Date(timeIntervalSince1970: seconds) }
        return value?.stringValue.flatMap { try? Date(String($0.prefix(10)), strategy: .iso8601.year().month().day()) }
    }

    /// "gpt-6.3-astra" → "GPT-6.3 Astra"
    static func displayName(_ id: String) -> String {
        let words = id.split(separator: "-")
        guard words.count > 1, words[0] == "gpt" else { return id }
        return (["GPT-\(words[1])"] + words.dropFirst(2).map { $0.prefix(1).uppercased() + $0.dropFirst() }).joined(separator: " ")
    }

    static func error(_ failure: ProviderFailure) -> AgentError {
        error(
            code: failure.error?["code"]?.stringValue ?? failure.error?["type"]?.stringValue,
            status: failure.status, message: failure.message, retryAfter: failure.retryAfter
        )
    }

    static func error(code: String?, status: Int?, message: String, retryAfter: TimeInterval? = nil) -> AgentError {
        let code = code ?? ""
        // Paying or raising a limit is the only way out of these, so trying again is useless.
        if code == "insufficient_quota" || code == "credit_balance_exhausted" || code == "organization_usage_limit_exceeded"
            || code.hasSuffix("spend_limit_exceeded") {
            return .unavailable(message)
        }
        if isRefusal(code: code) { return .unavailable(message) }
        switch (code, status) {
        case ("invalid_api_key", _), (_, 401): return .unauthorized(.openAIAPI)
        case ("rate_limit_exceeded", _), (_, 429): return .rateLimited(retryAfter: retryAfter)
        case ("server_error", _), ("server_is_overloaded", _): return .overloaded
        case ("model_not_found", _), (_, 403), (_, 404): return .unavailable(message)
        case (_, let status?) where status >= 500: return .overloaded
        default: return .invalidResponse(message)
        }
    }

    /// Codes that end an answer because of what was asked, not because something broke.
    static func isRefusal(code: String?) -> Bool {
        guard let code else { return false }
        return [
            "content_filter", "content_policy_violation", "invalid_prompt", "bio_policy", "cyber_policy",
            "misalignment_policy_violation",
        ].contains(code)
    }
}

struct OpenAIStreamDecoder: ProviderStreamDecoder {
    private(set) var isFinished = false
    private var sawToolCall = false
    private var sawRefusal = false
    private var sawText = false

    mutating func consume(_ event: ServerSentEvent) throws -> [AgentEvent] {
        if event.data == "[DONE]" { return [] }
        guard let data = try? JSONValue(parsing: event.data) else {
            throw AgentError.unreadable
        }
        switch data["type"]?.stringValue ?? event.event {
        case "response.output_item.added":
            return added(data["item"] ?? .null)
        case "response.output_text.delta":
            return text(data["delta"]?.stringValue)
        case "response.refusal.delta":
            sawRefusal = true
            return text(data["delta"]?.stringValue)
        case "response.reasoning_summary_part.added":
            return (data["summary_index"]?.intValue ?? 0) > 0 ? [.reasoningDelta("\n\n")] : []
        case "response.reasoning_summary_text.delta":
            return data["delta"]?.stringValue.map { [.reasoningDelta($0)] } ?? []
        case "response.output_item.done":
            return done(data["item"] ?? .null)
        case "response.completed":
            return finish(sawRefusal ? .refusal : sawToolCall ? .toolUse : .endTurn, data["response"])
        case "response.incomplete":
            let reason = data["response"]?["incomplete_details"]?["reason"]?.stringValue
            return finish(OpenAIResponses.isRefusal(code: reason) ? .refusal : .maxTokens, data["response"])
        case "response.failed":
            return try fail(data["response"]?["error"], response: data["response"])
        case "error":
            return try fail(data["error"] ?? data, response: nil)
        default:
            return []
        }
    }

    private mutating func added(_ item: JSONValue) -> [AgentEvent] {
        switch item["type"]?.stringValue {
        case "function_call":
            guard let id = item["call_id"]?.stringValue else { return [] }
            return [.toolCallStarted(id: id, name: item["name"]?.stringValue ?? "")]
        case "message" where sawText:
            // A remark and the final answer are separate messages in one response.
            return [.textDelta("\n\n")]
        default:
            return []
        }
    }

    private mutating func text(_ delta: String?) -> [AgentEvent] {
        guard let delta, !delta.isEmpty else { return [] }
        sawText = true
        return [.textDelta(delta)]
    }

    private mutating func done(_ item: JSONValue) -> [AgentEvent] {
        switch item["type"]?.stringValue {
        case "function_call":
            sawToolCall = true
            return [.toolCall(ToolCall(
                id: item["call_id"]?.stringValue ?? UUID().uuidString, name: item["name"]?.stringValue ?? "",
                arguments: ToolArguments.parse(item["arguments"]?.stringValue ?? "")
            ))]
        case "reasoning":
            var kept = item.objectValue ?? [:]
            kept["status"] = nil
            let summary = (item["summary"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n\n")
            return [.reasoning(text: summary, signature: JSONValue.object(kept).jsonString)]
        default:
            return []
        }
    }

    private mutating func finish(_ reason: StopReason, _ response: JSONValue?) -> [AgentEvent] {
        isFinished = true
        let usage = response?["usage"].map {
            AgentEvent.usage(TokenUsage(input: $0["input_tokens"]?.intValue ?? 0, output: $0["output_tokens"]?.intValue ?? 0))
        }
        return [usage, .completed(reason)].compactMap { $0 }
    }

    private mutating func fail(_ error: JSONValue?, response: JSONValue?) throws -> [AgentEvent] {
        let code = error?["code"]?.stringValue
        if OpenAIResponses.isRefusal(code: code) { return finish(.refusal, response) }
        throw OpenAIResponses.error(code: code, status: nil, message: error?["message"]?.stringValue ?? "")
    }
}
