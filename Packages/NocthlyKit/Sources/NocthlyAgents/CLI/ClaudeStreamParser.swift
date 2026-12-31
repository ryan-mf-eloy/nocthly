import Foundation
import NocthlyCore

/// Turns Claude Code's `stream-json` messages into agent events.
struct ClaudeStreamParser {
    enum Outcome: Hashable {
        case completed(StopReason)
        case failed(AgentError)
        /// The session to resume is not on this Mac any more.
        case sessionNotFound
    }

    private(set) var outcome: Outcome?
    private static let toolPrefix = "mcp__\(CLIBridge.serverName)__"

    private var messageID = ""
    /// Text already sent as deltas and not yet seen in a finished block, by message.
    private var streamedText: [String: String] = [:]
    private var toolCalls: Set<String> = []
    /// Why the last request failed, as Claude Code classifies it.
    private var errorKind: String?
    private var limitResetsAt: Double?

    mutating func read(_ message: JSONValue) -> [AgentEvent] {
        // Messages of a subagent, which has no place in this conversation.
        if message["parent_tool_use_id"]?.stringValue != nil { return [] }
        switch message["type"]?.stringValue {
        case "system" where message["subtype"] == "init":
            return message["session_id"]?.stringValue.map { [.session(id: $0)] } ?? []
        case "stream_event": return readStreamEvent(message["event"] ?? .null)
        case "assistant": return readAssistant(message)
        case "user": return readToolResults(message)
        case "rate_limit_event":
            let info = message["rate_limit_info"]
            limitResetsAt = info?["status"] == "rejected" ? info?["resetsAt"]?.doubleValue : nil
            return []
        case "result": return readResult(message)
        default: return []
        }
    }

    private mutating func readStreamEvent(_ event: JSONValue) -> [AgentEvent] {
        switch event["type"]?.stringValue {
        case "message_start":
            messageID = event["message"]?["id"]?.stringValue ?? ""
            return []
        case "content_block_start":
            let block = event["content_block"]
            guard block?["type"] == "tool_use", let id = block?["id"]?.stringValue,
                let name = Self.toolName(block?["name"]) else { return [] }
            return [.toolCallStarted(id: id, name: name)]
        case "content_block_delta":
            let delta = event["delta"]
            switch delta?["type"]?.stringValue {
            case "text_delta":
                guard let text = delta?["text"]?.stringValue, !text.isEmpty else { return [] }
                streamedText[messageID, default: ""] += text
                return [.textDelta(text)]
            case "thinking_delta":
                guard let text = delta?["thinking"]?.stringValue, !text.isEmpty else { return [] }
                return [.reasoningDelta(text)]
            default: return []
            }
        default: return []
        }
    }

    private mutating func readAssistant(_ message: JSONValue) -> [AgentEvent] {
        if let kind = message["error"]?.stringValue {
            // The text is a notice about the failure, not an answer. The result message ends the turn.
            errorKind = kind
            return []
        }
        errorKind = nil
        let id = message["message"]?["id"]?.stringValue ?? ""
        let blocks = message["message"]?["content"]?.arrayValue ?? []
        return blocks.flatMap { block -> [AgentEvent] in
            switch block["type"]?.stringValue {
            case "text": return remainder(of: block["text"]?.stringValue ?? "", in: id).map { [.textDelta($0)] } ?? []
            case "thinking":
                guard let text = block["thinking"]?.stringValue, !text.isEmpty else { return [] }
                return [.reasoning(text: text, signature: block["signature"]?.stringValue)]
            case "tool_use":
                guard let id = block["id"]?.stringValue, let name = Self.toolName(block["name"]) else { return [] }
                toolCalls.insert(id)
                return [.toolCall(ToolCall(id: id, name: name, arguments: block["input"] ?? [:]))]
            default: return []
            }
        }
    }

    /// The part of a finished text block that did not arrive as deltas.
    private mutating func remainder(of text: String, in message: String) -> String? {
        let streamed = streamedText[message] ?? ""
        if streamed.hasPrefix(text) {
            streamedText[message] = String(streamed.dropFirst(text.count))
            return nil
        }
        streamedText[message] = nil
        guard text.hasPrefix(streamed) else { return nil }
        return String(text.dropFirst(streamed.count))
    }

    private mutating func readToolResults(_ message: JSONValue) -> [AgentEvent] {
        let results = (message["message"]?["content"]?.arrayValue ?? []).filter { $0["type"] == "tool_result" }
        let details = results.count == 1 ? message["tool_use_result"] : nil
        return results.compactMap { block in
            guard let id = block["tool_use_id"]?.stringValue, toolCalls.remove(id) != nil else { return nil }
            let links = (details?["resourceLinks"]?.arrayValue ?? []).compactMap { link -> ToolContent? in
                link["uri"]?.stringValue.map {
                    .link(url: $0, title: (link["title"] ?? link["name"])?.stringValue)
                }
            }
            let structured = details?["structuredContent"]?.unlessNull
            return .toolResult(ToolResult(
                callID: id, content: CLIToolContent.parse(block["content"]) + links, structured: structured,
                isError: block["is_error"]?.boolValue ?? false
            ))
        }
    }

    /// The session is gone, or it belongs to an account the person is no longer signed in to. Claude Code continues the
    /// second kind only when told to; a new session with what is saved here does not depend on either.
    /// See https://code.claude.com/docs/en/errors.md
    static func saysSessionIsLost(_ text: String) -> Bool {
        ["No conversation found", "This session was started with", "this session can't continue on your current sign-in"].contains(where: text.contains)
    }

    private mutating func readResult(_ message: JSONValue) -> [AgentEvent] {
        let errors = (message["errors"]?.arrayValue ?? []).compactMap(\.stringValue)
        let text = message["result"]?.stringValue ?? errors.joined(separator: "\n")
        let failed = message["is_error"]?.boolValue ?? (message["subtype"] != "success")
        if failed {
            if (errors + [text]).contains(where: Self.saysSessionIsLost) {
                outcome = .sessionNotFound
                return []
            }
            outcome = failure(status: message["api_error_status"]?.intValue, text: text)
        } else {
            outcome = .completed(Self.stopReason(message["stop_reason"]?.stringValue))
        }
        guard let usage = message["usage"], case .completed = outcome else { return [] }
        let input = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            .compactMap { usage[$0]?.intValue }.reduce(0, +)
        return [.usage(TokenUsage(input: input, output: usage["output_tokens"]?.intValue ?? 0))]
    }

    private func failure(status: Int?, text: String) -> Outcome {
        let message = text.isEmpty ? L("O Claude Code parou com um erro.", "Claude Code stopped with an error.") : text
        switch errorKind {
        case "authentication_failed", "oauth_org_not_allowed": return .failed(.unauthorized(.claudeCLI))
        case "rate_limit": return .failed(.rateLimited(retryAfter: retryAfter))
        case "overloaded", "server_error": return .failed(.overloaded)
        case "max_output_tokens": return .completed(.maxTokens)
        case "billing_error", "account_on_hold", "model_not_found", "invalid_request":
            return .failed(.unavailable(message))
        default: break
        }
        switch status {
        case 401?, 403?: return .failed(.unauthorized(.claudeCLI))
        case 429?: return .failed(.rateLimited(retryAfter: retryAfter))
        case let status? where status >= 500: return .failed(.overloaded)
        default: break
        }
        if text.contains("Not logged in") || text.contains("/login") { return .failed(.unauthorized(.claudeCLI)) }
        if status == nil, text.hasPrefix("API Error") { return .failed(.network(message)) }
        return .failed(.unavailable(message))
    }

    private var retryAfter: TimeInterval? {
        limitResetsAt.map { max(0, $0 - Date().timeIntervalSince1970) }
    }

    private static func toolName(_ name: JSONValue?) -> String? {
        guard let name = name?.stringValue, name.hasPrefix(toolPrefix) else { return nil }
        return String(name.dropFirst(toolPrefix.count))
    }

    private static func stopReason(_ reason: String?) -> StopReason {
        switch reason {
        case "max_tokens", "model_context_window_exceeded": .maxTokens
        case "refusal": .refusal
        default: .endTurn
        }
    }
}
