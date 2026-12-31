import Foundation
import NocthlyCore

/// Turns the updates of one Agent Client Protocol prompt into agent events, and decides what the agent may do.
struct ACPTurnMapper {
    private struct Call {
        var name: String?
        var title = ""
        var kind = "other"
        var input: JSONValue?
        var output: JSONValue?
        var content: [JSONValue] = []
        var locations: [String] = []
        var status = "pending"
        var wasAsked = false
        var isStarted = false
        var isReported = false
        var isFinished = false
    }

    /// Set when the agent did something that needed permission without asking for it.
    private(set) var brokeRules = false

    private let toolNames: Set<String>
    private let home: String
    private var calls: [String: Call] = [:]
    private var messageID: String?
    private var hasText = false

    /// How a tool of ours may be called: the documented form first.
    private static let toolPrefixes = ["mcp_", "mcp__", ""].flatMap { start in
        ["_", "__", "/"].map { "\(start)\(CLIBridge.serverName)\($0)" }
    }
    private static let changes: Set<String> = ["edit", "delete", "move"]

    /// - Parameter home: the user's home folder, where the app keeps files of its own.
    init(toolNames: some Sequence<String>, home: String) {
        self.toolNames = Set(toolNames)
        self.home = home
    }

    // MARK: - Updates

    mutating func read(_ update: JSONValue) -> [AgentEvent] {
        switch update["sessionUpdate"]?.stringValue {
        case "agent_message_chunk":
            guard let text = update["content"]?["text"]?.stringValue, !text.isEmpty else { return [] }
            let id = update["messageId"]?.stringValue
            let separator = hasText && id != messageID ? "\n\n" : ""
            messageID = id
            hasText = true
            return [.textDelta(separator + text)]
        case "agent_thought_chunk":
            guard let text = update["content"]?["text"]?.stringValue, !text.isEmpty else { return [] }
            return [.reasoningDelta(text)]
        case "tool_call", "tool_call_update": return readCall(update)
        default: return []
        }
    }

    private mutating func readCall(_ update: JSONValue) -> [AgentEvent] {
        guard let id = update["toolCallId"]?.stringValue else { return [] }
        var call = calls[id] ?? Call()
        merge(update, into: &call)
        defer { calls[id] = call }

        guard let tool = nocthlyTool(call) else {
            if call.status == "completed", !call.wasAsked, changesTheMac(call) { brokeRules = true }
            return []
        }
        var events: [AgentEvent] = []
        if !call.isStarted {
            call.isStarted = true
            events.append(.toolCallStarted(id: id, name: tool.name))
        }
        let isOver = call.status == "completed" || call.status == "failed"
        if !call.isReported, call.input != nil || isOver {
            call.isReported = true
            events.append(.toolCall(ToolCall(id: id, name: tool.name, arguments: tool.arguments)))
        }
        if isOver, !call.isFinished {
            call.isFinished = true
            events.append(.toolResult(result(of: call, id: id)))
        }
        return events
    }

    private func merge(_ update: JSONValue, into call: inout Call) {
        if let name = update["name"]?.stringValue { call.name = name }
        if let title = update["title"]?.stringValue { call.title = title }
        if let kind = update["kind"]?.stringValue { call.kind = kind }
        if let status = update["status"]?.stringValue { call.status = status }
        if let input = update["rawInput"], !input.isNull { call.input = input }
        if let output = update["rawOutput"], !output.isNull { call.output = output }
        if let content = update["content"]?.arrayValue { call.content = content }
        if let locations = update["locations"]?.arrayValue {
            call.locations = locations.compactMap { $0["path"]?.stringValue }
        }
    }

    private func result(of call: Call, id: String) -> ToolResult {
        let blocks = call.content.compactMap { $0["type"] == "content" ? $0["content"] : nil }
        var content = CLIToolContent.parse(.array(blocks))
        if content.isEmpty { content = CLIToolContent.parse(call.output?["content"] ?? call.output) }
        return ToolResult(
            callID: id, content: content,
            structured: call.output?["structuredContent"]?.unlessNull,
            isError: call.status == "failed" || call.output?["isError"]?.boolValue == true
        )
    }

    // MARK: - Permission

    /// The option to answer a permission request with, or nil when there is no way to say no but to cancel.
    ///
    /// Only two things are allowed: Nocthly's own tools, because Nocthly asks the user itself, and reading the
    /// description files the app writes for them.
    mutating func answer(_ request: JSONValue) -> String? {
        let update = request["toolCall"] ?? .null
        let id = update["toolCallId"]?.stringValue ?? ""
        var call = calls[id] ?? Call()
        merge(update, into: &call)
        call.wasAsked = true
        calls[id] = call

        let isAllowed = nocthlyTool(call) != nil || readsToolDescriptions(call)
        let kinds = isAllowed ? ["allow_once", "allow_always"] : ["reject_once", "reject_always"]
        let options = request["options"]?.arrayValue ?? []
        for kind in kinds {
            if let option = options.first(where: { $0["kind"]?.stringValue == kind }) {
                return option["optionId"]?.stringValue
            }
        }
        return nil
    }

    /// Tools loaded up front are called by name; the others through `call_mcp_tool`.
    private func nocthlyTool(_ call: Call) -> (name: String, arguments: JSONValue)? {
        // Without a name only the title is left, and that can hold a command the model wrote.
        if call.name == nil, call.kind == "execute" || Self.changes.contains(call.kind) { return nil }
        if call.name == nil || call.name == "call_mcp_tool", let server = call.input?["ServerName"]?.stringValue {
            guard server == CLIBridge.serverName, let name = call.input?["ToolName"]?.stringValue,
                toolNames.contains(name) else { return nil }
            return (name, Self.object(call.input?["Arguments"]))
        }
        let label = call.name ?? call.title
        for prefix in Self.toolPrefixes where label.hasPrefix(prefix) {
            let name = String(label.dropFirst(prefix.count))
            if toolNames.contains(name) { return (name, Self.object(call.input)) }
        }
        return nil
    }

    private static func object(_ value: JSONValue?) -> JSONValue {
        if let text = value?.stringValue { return (try? JSONValue(parsing: text)) ?? .string(text) }
        return value ?? [:]
    }

    private func readsToolDescriptions(_ call: Call) -> Bool {
        call.kind == "read" && !call.locations.isEmpty && call.locations.allSatisfy {
            isInside(".gemini/antigravity-cli/mcp/\(CLIBridge.serverName)", $0)
        }
    }

    private func changesTheMac(_ call: Call) -> Bool {
        if call.kind == "execute" { return true }
        // The app keeps plans and notes of its own in its folder, and does not ask about those.
        return Self.changes.contains(call.kind) && call.locations.contains { !isInside(".gemini", $0) }
    }

    private func isInside(_ folder: String, _ path: String) -> Bool {
        let base = URL(filePath: home).appending(path: folder).standardizedFileURL.path
        return URL(filePath: path).standardizedFileURL.path.hasPrefix(base + "/")
    }
}
