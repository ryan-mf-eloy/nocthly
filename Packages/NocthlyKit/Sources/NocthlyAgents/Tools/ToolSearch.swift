import Foundation
import NocthlyCore

/// Keeps the tool list short: with many connections, the model gets the native tools plus two that find and run the rest.
enum ToolSearch {
    static let limit = 40
    static let findName = "find_tools"
    static let useName = "use_tool"

    static var find: ToolDescriptor { ToolDescriptor(
        name: findName, title: L("Buscar ferramentas", "Find tools"),
        description: """
            Searches the tools of the services the person connected, such as documents, mail, chat, issues or payments. \
            Returns the matching tools with their input schemas. Run one with use_tool.
            """,
        inputSchema: [
            "type": "object",
            "properties": [
                "query": ["type": "string", "description": "Service and action, in English, e.g. \"notion search pages\"."],
            ],
            "required": ["query"], "additionalProperties": false,
        ],
        access: .read
    ) }

    static var use: ToolDescriptor { ToolDescriptor(
        name: useName, title: L("Usar ferramenta", "Use a tool"),
        description: "Runs a tool found with find_tools.",
        inputSchema: [
            "type": "object",
            "properties": [
                "name": ["type": "string", "description": "Exact name returned by find_tools."],
                "arguments": ["type": "object", "description": "Arguments that fit the tool's input schema."],
            ],
            "required": ["name", "arguments"], "additionalProperties": false,
        ],
        access: .read
    ) }

    /// What the model is offered. The order never changes between requests, so providers can reuse their cache.
    static func offered(native: [ToolDescriptor], connected: [ToolDescriptor]) -> [ToolDescriptor] {
        native.count + connected.count > limit ? native + [find, use] : native + connected
    }

    static func matches(_ query: String, in tools: [ToolDescriptor], services: [UUID: String], limit: Int = 8) -> [ToolDescriptor] {
        let terms = Set(words(query))
        guard !terms.isEmpty else { return [] }
        let scored = tools.map { tool -> (tool: ToolDescriptor, score: Int) in
            let name = words(tool.name) + words(tool.title), description = Set(words(tool.description))
            var service: [String] = []
            if case .connection(let id, _) = tool.origin { service = words(services[id] ?? "") }
            let score = terms.reduce(0) { total, term in
                total + (name.contains(term) ? 4 : name.contains { $0.hasPrefix(term) || term.hasPrefix($0) } ? 2 : 0)
                    + (service.contains(term) ? 3 : 0) + (description.contains(term) ? 1 : 0)
            }
            return (tool, score)
        }
        return scored.filter { $0.score > 0 }
            .sorted { ($1.score, $0.tool.name) < ($0.score, $1.tool.name) }
            .prefix(limit).map(\.tool)
    }

    static func answer(to call: ToolCall, tools: [ToolDescriptor], services: [UUID: String]) -> ToolResult {
        let found = matches(call.arguments["query"]?.stringValue ?? "", in: tools, services: services)
        guard !found.isEmpty else {
            let names = Set(services.values).sorted().joined(separator: ", ")
            return .text("No tool matches. Connected services: \(names.isEmpty ? "none" : names). Try other words.", callID: call.id)
        }
        let list = found.map { tool -> JSONValue in
            [
                "name": .string(tool.name), "description": .string(String(tool.description.prefix(600))),
                "input_schema": tool.inputSchema,
            ]
        }
        return .text(JSONValue.array(list).jsonString, callID: call.id)
    }

    /// Lowercase, without accents, also splitting "searchPages" and "search_pages".
    private static func words(_ text: String) -> [String] {
        var separated = ""
        var previous: Character = " "
        for character in text {
            if character.isUppercase, previous.isLowercase { separated.append(" ") }
            separated.append(character)
            previous = character
        }
        return separated.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 }
    }
}
