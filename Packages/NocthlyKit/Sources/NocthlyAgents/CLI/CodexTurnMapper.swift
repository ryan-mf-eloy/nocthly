import Foundation
import NocthlyCore

/// Turns the notifications of one Codex turn into agent events.
struct CodexTurnMapper {
    enum Outcome: Hashable {
        case completed(StopReason)
        case failed(AgentError)
    }

    private(set) var outcome: Outcome?
    private var streamedText: [String: String] = [:]
    private var streamedReasoning: Set<String> = []
    private var hasText = false
    private var lastError: JSONValue?

    mutating func read(_ method: String, _ params: JSONValue) -> [AgentEvent] {
        switch method {
        case "item/started": return readStarted(params["item"] ?? .null)
        case "item/completed": return readCompleted(params["item"] ?? .null)
        case "item/agentMessage/delta":
            guard let text = params["delta"]?.stringValue, !text.isEmpty else { return [] }
            let id = params["itemId"]?.stringValue ?? ""
            // Codex may write several messages in one turn, with nothing between them.
            let separator = streamedText[id] == nil && hasText ? "\n\n" : ""
            streamedText[id, default: ""] += text
            hasText = true
            return [.textDelta(separator + text)]
        case "item/reasoning/summaryTextDelta", "item/reasoning/textDelta":
            guard let text = params["delta"]?.stringValue, !text.isEmpty else { return [] }
            streamedReasoning.insert(params["itemId"]?.stringValue ?? "")
            return [.reasoningDelta(text)]
        case "item/reasoning/summaryPartAdded":
            let id = params["itemId"]?.stringValue ?? ""
            return streamedReasoning.contains(id) ? [.reasoningDelta("\n\n")] : []
        case "thread/tokenUsage/updated":
            guard let last = params["tokenUsage"]?["last"] else { return [] }
            return [.usage(TokenUsage(
                input: last["inputTokens"]?.intValue ?? 0, output: last["outputTokens"]?.intValue ?? 0
            ))]
        case "error":
            if params["willRetry"]?.boolValue != true { lastError = params["error"] }
            return []
        case "turn/completed":
            finish(params["turn"] ?? .null)
            return []
        default: return []
        }
    }

    private mutating func readStarted(_ item: JSONValue) -> [AgentEvent] {
        switch item["type"]?.stringValue {
        case "mcpToolCall" where item["server"]?.stringValue == CLIBridge.serverName:
            guard let id = item["id"]?.stringValue, let name = item["tool"]?.stringValue else { return [] }
            return [
                .toolCallStarted(id: id, name: name),
                .toolCall(ToolCall(id: id, name: name, arguments: Self.arguments(item["arguments"]))),
            ]
        case "commandExecution":
            // Commands are switched off. A version that runs one anyway cannot be trusted with the turn.
            outcome = .failed(.unavailable(L(
                "O Codex tentou executar um comando, o que o Nocthly não permite. Atualize o Codex e tente de novo.",
                "Codex tried to run a command, which Nocthly does not allow. Update Codex and try again."
            )))
            return []
        default: return []
        }
    }

    private mutating func readCompleted(_ item: JSONValue) -> [AgentEvent] {
        guard let id = item["id"]?.stringValue else { return [] }
        switch item["type"]?.stringValue {
        case "agentMessage":
            let text = item["text"]?.stringValue ?? ""
            let streamed = streamedText[id] ?? ""
            guard text.count > streamed.count, text.hasPrefix(streamed) else { return [] }
            let separator = streamed.isEmpty && hasText ? "\n\n" : ""
            streamedText[id] = text
            hasText = true
            return [.textDelta(separator + text.dropFirst(streamed.count))]
        case "reasoning":
            let parts = [item["summary"], item["content"]].compactMap { $0?.arrayValue?.compactMap(\.stringValue) }
            guard let text = parts.first(where: { !$0.isEmpty })?.joined(separator: "\n\n"), !text.isEmpty else {
                return []
            }
            return [.reasoning(text: text, signature: nil)]
        case "mcpToolCall" where item["server"]?.stringValue == CLIBridge.serverName:
            let result = item["result"]
            if let message = item["error"]?["message"]?.stringValue {
                return [.toolResult(.text(message, callID: id, isError: true))]
            }
            let structured = result?["structuredContent"]?.unlessNull
            return [.toolResult(ToolResult(
                callID: id, content: CLIToolContent.parse(result?["content"]), structured: structured,
                isError: item["status"]?.stringValue == "failed" || result?["isError"]?.boolValue == true
            ))]
        default: return []
        }
    }

    private mutating func finish(_ turn: JSONValue) {
        guard outcome == nil else { return }
        switch turn["status"]?.stringValue {
        case "interrupted": outcome = .completed(.cancelled)
        case "failed":
            let error = turn["error"]?.unlessNull ?? lastError
            outcome = .failed(Self.error(error ?? .null))
        default: outcome = .completed(.endTurn)
        }
    }

    /// Codex hands the model's arguments over as an object, or as text when it could not parse them.
    private static func arguments(_ value: JSONValue?) -> JSONValue {
        if let text = value?.stringValue { return (try? JSONValue(parsing: text)) ?? .string(text) }
        return value?.unlessNull ?? [:]
    }

    static func error(_ error: JSONValue) -> AgentError {
        let text = [error["message"], error["additionalDetails"]].compactMap { $0?.stringValue }.first { !$0.isEmpty }
        let message = text ?? L("O Codex parou com um erro.", "Codex stopped with an error.")
        let info = error["codexErrorInfo"]
        let kind = info?.stringValue ?? info?.objectValue?.keys.first
        let status = info?.objectValue?.values.first?["httpStatusCode"]?.intValue
        if kind == "unauthorized" || status == 401 { return .unauthorized(.codexCLI) }
        // The plan's own limit lasts for hours, and the message says when it ends.
        if kind == "usageLimitExceeded" { return .unavailable(message) }
        if kind == "rateLimitExceeded" || status == 429 { return .rateLimited(retryAfter: nil) }
        if kind == "serverOverloaded" || kind == "policyCapacityUnavailable" || kind == "internalServerError" {
            return .overloaded
        }
        if let status, status >= 500 { return .overloaded }
        switch kind {
        case "httpConnectionFailed", "responseStreamConnectionFailed", "responseStreamDisconnected",
            "responseTooManyFailedAttempts":
            return .network(message)
        default: return .unavailable(message)
        }
    }
}
