import Foundation
import NocthlyCore

/// Gemini through the Interactions API, with the user's own key. Nothing is stored on their side.
public struct GeminiBackend: AgentBackend {
    public static let defaultModel = "gemini-helium"
    public static let lightModel = "gemini-3.5-flash-lite"

    public let id = BackendID.geminiAPI
    public let runsToolLoop = false
    private let client: ProviderClient
    private let baseURL: URL

    public init(
        secrets: any SecretStore, transport: any HTTPTransport,
        baseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!
    ) {
        client = ProviderClient(backend: .geminiAPI, secrets: secrets, transport: transport)
        self.baseURL = baseURL
    }

    public func availability() async -> BackendAvailability { client.availability() }

    /// The chat models the key can use. Falls back to the built-in list when the service cannot be reached.
    public func models() async throws -> [ModelInfo] {
        do {
            var models: [(id: String, info: ModelInfo)] = []
            var pageToken: String?
            for _ in 0..<5 {
                var query = ["pageSize": "200"]
                query["pageToken"] = pageToken
                let page = try await client.json(
                    HTTPTransportRequest(url: providerURL(baseURL, "v1beta/models", query: query), headers: try headers()),
                    mapping: GeminiInteractions.error
                )
                models += (page["models"]?.arrayValue ?? []).compactMap(GeminiInteractions.model).map { ($0.ref.model, $0) }
                pageToken = page["nextPageToken"]?.stringValue
                if pageToken?.isEmpty ?? true { break }
            }
            return models.isEmpty ? ModelCatalog.gemini.offlineModels : ModelCatalog.gemini.arranged(models)
        } catch let error as AgentError where error.isTransient {
            return ModelCatalog.gemini.offlineModels
        }
    }

    public func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        .agentEvents { emit in
            try await client.stream(
                HTTPTransportRequest(
                    method: "POST", url: providerURL(baseURL, "v1beta/interactions", query: ["alt": "sse"]), headers: try headers(),
                    body: Data(GeminiInteractions.body(for: request).jsonString.utf8), idleTimeout: 300
                ),
                decoder: GeminiStreamDecoder(), mapping: GeminiInteractions.error, emit: emit
            )
        }
    }

    private func headers() throws -> [String: String] {
        ["x-goog-api-key": try client.key(), "content-type": "application/json"]
    }
}

/// Mapping between Nocthly's types and the Interactions API.
enum GeminiInteractions {
    // MARK: Request

    static func body(for request: AgentRequest) -> JSONValue {
        let model = request.model.isEmpty ? GeminiBackend.defaultModel : request.model
        let effort = request.effort.flatMap { ModelCatalog.gemini.info(model)?.effort(closestTo: $0) }
        var generation: [String: JSONValue] = [
            "max_output_tokens": .int(max(request.outputLimit(thinking: effort), 1)), "thinking_summaries": "auto",
        ]
        if let effort { generation["thinking_level"] = .string(effort.rawValue) }
        var body: [String: JSONValue] = [
            "model": .string(model),
            "input": .array(steps(request.messages, originals: request.originals)),
            "generation_config": .object(generation),
            "store": false,
            "stream": true,
        ]
        if !request.system.isEmpty { body["system_instruction"] = .string(request.system) }
        if !request.tools.isEmpty {
            body["tools"] = .array(request.tools.map { tool in
                [
                    "type": "function", "name": .string(tool.name), "description": .string(tool.description),
                    "parameters": tool.portableSchema,
                ]
            })
        }
        return .object(body)
    }

    private static func steps(_ messages: [ChatMessage], originals: [UUID: Data]) -> [JSONValue] {
        var names: [String: String] = [:]
        for call in messages.flatMap(\.toolCalls) { names[call.id] = call.name }
        return messages.flatMap { message -> [JSONValue] in
            switch message.role {
            case .user:
                let content = message.parts.compactMap { contentItem($0, originals) }
                return content.isEmpty ? [] : [["type": "user_input", "content": .array(content)]]
            case .assistant:
                return assistantSteps(message)
            case .tool:
                return message.parts.compactMap { part in
                    guard case .toolResult(let result) = part else { return nil }
                    return [
                        "type": "function_result", "call_id": .string(result.callID),
                        "name": .string(names[result.callID] ?? ""), "is_error": .bool(result.isError),
                        "result": .array(result.content.compactMap { item in
                            if case .image(let image) = item { return imageItem(image) }
                            return item.plainText.isEmpty ? nil : ["type": "text", "text": .string(item.plainText)]
                        }),
                    ]
                }
            }
        }
    }

    private static func assistantSteps(_ message: ChatMessage) -> [JSONValue] {
        let isOwn = message.model?.backend == .geminiAPI
        var steps: [JSONValue] = []
        var callSignatures: [String: JSONValue] = [:]
        for part in message.parts {
            switch part {
            case .text(let text) where !text.isEmpty:
                steps.append(["type": "model_output", "content": [["type": "text", "text": .string(text)]]])
            case .reasoning(_, let signature):
                guard isOwn, let signature, let step = try? JSONValue(parsing: signature) else { continue }
                if step["type"] == "thought" {
                    steps.append(step)
                } else if let id = step["id"]?.stringValue {
                    callSignatures[id] = step["signature"]
                }
            case .toolCall(let call):
                var step: [String: JSONValue] = [
                    "type": "function_call", "id": .string(call.id), "name": .string(call.name), "arguments": call.arguments,
                ]
                step["signature"] = callSignatures[call.id]
                steps.append(.object(step))
            case .text, .image, .file, .reference, .toolResult:
                continue
            }
        }
        return steps
    }

    private static func contentItem(_ part: MessagePart, _ originals: [UUID: Data]) -> JSONValue? {
        switch part {
        case .text(let text): text.isEmpty ? nil : ["type": "text", "text": .string(text)]
        case .image(let image): imageItem(image)
        case .file(let file): fileItem(file, originals[file.id])
        case .reference, .reasoning, .toolCall, .toolResult: nil
        }
    }

    private static func fileItem(_ file: FileAttachment, _ data: Data?) -> JSONValue {
        guard let data else { return ["type": "text", "text": .string(file.mention)] }
        let type = switch file.kind {
        case .audio: "audio"
        case .video: "video"
        default: "document"
        }
        return ["type": .string(type), "data": .string(data.base64EncodedString()), "mime_type": .string(file.mimeType)]
    }

    private static func imageItem(_ image: ImageAttachment) -> JSONValue {
        ["type": "image", "data": .string(image.data.base64EncodedString()), "mime_type": .string(image.mimeType)]
    }

    // MARK: Answers

    static func model(_ item: JSONValue) -> ModelInfo? {
        guard let name = item["name"]?.stringValue else { return nil }
        let id = name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
        let excluded = [
            "image", "banana", "tts", "live", "audio", "transcribe", "omni", "embedding", "robotics", "computer-use", "translate",
            "decision",
        ]
        // On their way out, or already answered by another model.
        let replaced = ["gemini-4-argon", "gemini-3.7-flash", "gemini-3.5-flash", "gemini-2.5-pro", "gemini-2.5-flash"]
        let methods = item["supportedGenerationMethods"]?.arrayValue ?? ["generateContent"]
        guard id.hasPrefix("gemini-"), methods.contains("generateContent"), !excluded.contains(where: id.contains),
              !replaced.contains(id) else { return nil }
        let ref = ModelRef(backend: .geminiAPI, model: id)
        return ModelCatalog.gemini.info(id) ?? ModelInfo(ref: ref, name: item["displayName"]?.stringValue ?? id)
    }

    static func error(_ failure: ProviderFailure) -> AgentError {
        // Older endpoints use a number for the code and name the cause elsewhere.
        let reasons = (failure.error?["details"]?.arrayValue ?? []).compactMap { $0["reason"]?.stringValue }
        if reasons.contains("API_KEY_INVALID") { return .unauthorized(.geminiAPI) }
        return error(
            code: failure.error?["code"]?.stringValue ?? failure.error?["status"]?.stringValue?.lowercased(),
            status: failure.status, message: failure.message, retryAfter: failure.retryAfter
        )
    }

    static func error(code: String?, status: Int?, message: String, retryAfter: TimeInterval? = nil) -> AgentError {
        switch (code ?? "", status) {
        case ("quota_exceeded", _), ("payment_required", _), (_, 402): return .unavailable(message)
        case ("authentication", _), ("unauthenticated", _), (_, 401): return .unauthorized(.geminiAPI)
        case ("rate_limit_exceeded", _), ("too_many_requests", _), (_, 429): return .rateLimited(retryAfter: retryAfter)
        case ("permission_denied", _), ("not_found", _), ("model_not_found", _), (_, 403), (_, 404): return .unavailable(message)
        case ("api_error", _), ("service_unavailable", _), ("deadline_exceeded", _), ("gateway_timeout", _): return .overloaded
        case (_, let status?) where status >= 500: return .overloaded
        default: return .invalidResponse(message)
        }
    }

    static func isRefusal(code: String?) -> Bool {
        guard let code else { return false }
        return ["safety", "recitation", "language", "prohibited_content", "spii", "blocklist", "content_blocked"].contains(code)
            || code.hasPrefix("image_")
    }
}

struct GeminiStreamDecoder: ProviderStreamDecoder {
    private enum Step {
        case text
        case thought(summary: [JSONValue], signature: String)
        case call(id: String, name: String, arguments: JSONValue, json: String, signature: String)
    }

    private(set) var isFinished = false
    private var steps: [Int: Step] = [:]
    private var sawToolCall = false

    mutating func consume(_ event: ServerSentEvent) throws -> [AgentEvent] {
        if event.data == "[DONE]" { return [] }
        guard let data = try? JSONValue(parsing: event.data) else {
            throw AgentError.unreadable
        }
        let index = data["index"]?.intValue ?? 0
        switch data["event_type"]?.stringValue ?? event.event {
        case "step.start": return start(index, data["step"] ?? .null)
        case "step.delta": return delta(index, data["delta"] ?? .null)
        case "step.stop": return stop(index)
        case "interaction.completed": return try finish(data["interaction"] ?? .null)
        case "error": return try fail(data["error"])
        default: return []
        }
    }

    private mutating func start(_ index: Int, _ step: JSONValue) -> [AgentEvent] {
        switch step["type"]?.stringValue {
        case "model_output":
            steps[index] = .text
            let text = (step["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined()
            return text.isEmpty ? [] : [.textDelta(text)]
        case "thought":
            let summary = step["summary"]?.arrayValue ?? []
            steps[index] = .thought(summary: summary, signature: step["signature"]?.stringValue ?? "")
            let text = Self.text(of: summary)
            return text.isEmpty ? [] : [.reasoningDelta(text)]
        case "function_call":
            let id = step["id"]?.stringValue ?? UUID().uuidString, name = step["name"]?.stringValue ?? ""
            steps[index] = .call(
                id: id, name: name, arguments: step["arguments"] ?? [:], json: "", signature: step["signature"]?.stringValue ?? ""
            )
            return [.toolCallStarted(id: id, name: name)]
        default:
            return []
        }
    }

    private mutating func delta(_ index: Int, _ delta: JSONValue) -> [AgentEvent] {
        switch (delta["type"]?.stringValue, steps[index]) {
        case ("text", _):
            let text = delta["text"]?.stringValue ?? ""
            return text.isEmpty ? [] : [.textDelta(text)]
        case ("thought_summary", .thought(let summary, let signature)?):
            guard let item = delta["content"] else { return [] }
            steps[index] = .thought(summary: summary + [item], signature: signature)
            let text = item["text"]?.stringValue ?? ""
            return text.isEmpty ? [] : [.reasoningDelta(text)]
        case ("thought_signature", .thought(let summary, _)?):
            steps[index] = .thought(summary: summary, signature: delta["signature"]?.stringValue ?? "")
            return []
        case ("arguments_delta", .call(let id, let name, let arguments, let json, let signature)?):
            let more = delta["arguments"]?.stringValue ?? ""
            steps[index] = .call(id: id, name: name, arguments: arguments, json: json + more, signature: signature)
            return []
        default:
            return []
        }
    }

    private mutating func stop(_ index: Int) -> [AgentEvent] {
        switch steps.removeValue(forKey: index) {
        case .thought(let summary, let signature)?:
            // Kept whole: the API wants its thoughts back exactly as it sent them.
            var step: [String: JSONValue] = ["type": "thought", "signature": .string(signature)]
            if !summary.isEmpty { step["summary"] = .array(summary) }
            return [.reasoning(text: Self.text(of: summary), signature: signature.isEmpty ? nil : JSONValue.object(step).jsonString)]
        case .call(let id, let name, let arguments, let json, let signature)?:
            sawToolCall = true
            let call = AgentEvent.toolCall(ToolCall(id: id, name: name, arguments: json.isEmpty ? arguments : ToolArguments.parse(json)))
            guard !signature.isEmpty else { return [call] }
            let kept: JSONValue = ["type": "function_call", "id": .string(id), "signature": .string(signature)]
            return [.reasoning(text: "", signature: kept.jsonString), call]
        case .text?, nil:
            return []
        }
    }

    private mutating func finish(_ interaction: JSONValue) throws -> [AgentEvent] {
        let reason: StopReason
        switch interaction["status"]?.stringValue {
        case "requires_action": reason = .toolUse
        case "incomplete": reason = .maxTokens
        case "cancelled": reason = .cancelled
        case "failed": return try fail(interaction["error"])
        default: reason = sawToolCall ? .toolUse : .endTurn
        }
        isFinished = true
        guard let usage = interaction["usage"] else { return [.completed(reason)] }
        let output = (usage["total_output_tokens"]?.intValue ?? 0) + (usage["total_thought_tokens"]?.intValue ?? 0)
        return [.usage(TokenUsage(input: usage["total_input_tokens"]?.intValue ?? 0, output: output)), .completed(reason)]
    }

    private mutating func fail(_ error: JSONValue?) throws -> [AgentEvent] {
        let code = error?["code"]?.stringValue
        if GeminiInteractions.isRefusal(code: code) {
            isFinished = true
            return [.completed(.refusal)]
        }
        throw GeminiInteractions.error(code: code, status: nil, message: error?["message"]?.stringValue ?? "")
    }

    private static func text(of summary: [JSONValue]) -> String {
        summary.compactMap { $0["text"]?.stringValue }.joined()
    }
}
