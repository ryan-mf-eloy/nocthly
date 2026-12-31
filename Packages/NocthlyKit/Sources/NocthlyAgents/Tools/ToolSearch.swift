import Foundation
import NocthlyCore

/// Keeps the tool list short: with many connections, the model gets the native tools plus two that find and run the rest.
enum ToolSearch {
    static let limit = 40
    static let findName = "find_tools"
    static let useName = "use_tool"

    /// What a connection is called, for whoever has to choose one.
    struct Service: Hashable, Sendable {
        var name: String
        /// Whose it is, when the service has more than one.
        var account: String?
    }

    static var find: ToolDescriptor { ToolDescriptor(
        name: findName, title: L("Buscar ferramentas", "Find tools"),
        description: """
            Searches the tools of the services the person connected, such as documents, mail, chat, issues or payments. \
            Returns the matching tools with their input schemas. Run one with use_tool. When a service has more than one \
            account, a tool comes with one name for each of them.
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
    static func offered(native: [ToolDescriptor], connected: [ToolDescriptor], services: [UUID: Service]) -> [ToolDescriptor] {
        guard native.count + connected.count <= limit else { return native + [find, use] }
        return native + connected.map { tool in
            guard let account = service(of: tool, in: services)?.account else { return tool }
            var tool = tool
            tool.description = "For the account \(account). \(tool.description)"
            return tool
        }
    }

    private static func service(of tool: ToolDescriptor, in services: [UUID: Service]) -> Service? {
        guard case .connection(let id, _) = tool.origin else { return nil }
        return services[id]
    }

    /// The same tool of every account of its service, the one that fits best first.
    static func matches(_ query: String, in tools: [ToolDescriptor], services: [UUID: Service], limit: Int = 8) -> [[ToolDescriptor]] {
        let terms = Set(words(query))
        guard !terms.isEmpty else { return [] }
        let scored = tools.map { tool -> (tool: ToolDescriptor, score: Int) in
            let name = words(tool.name) + words(tool.title), description = Set(words(tool.description))
            let found = Self.service(of: tool, in: services), service = words(found?.name ?? "") + words(found?.account ?? "")
            let score = terms.reduce(0) { total, term in
                total + (name.contains(term) ? 4 : name.contains { $0.hasPrefix(term) || term.hasPrefix($0) } ? 2 : 0)
                    + (service.contains(term) ? 3 : 0) + (description.contains(term) ? 1 : 0)
            }
            return (tool, score)
        }
        var groups: [[ToolDescriptor]] = [], places: [String: Int] = [:]
        for tool in scored.filter({ $0.score > 0 }).sorted(by: { ($1.score, $0.tool.name) < ($0.score, $1.tool.name) }).map(\.tool) {
            var key = tool.name
            if let found = service(of: tool, in: services), found.account != nil, case .connection(_, let name) = tool.origin {
                key = "\(found.name)/\(name)"
            }
            if let place = places[key] {
                groups[place].append(tool)
            } else {
                places[key] = groups.count
                groups.append([tool])
            }
        }
        return Array(groups.prefix(limit))
    }

    static func answer(to call: ToolCall, tools: [ToolDescriptor], services: [UUID: Service]) -> ToolResult {
        let found = matches(call.arguments["query"]?.stringValue ?? "", in: tools, services: services)
        guard !found.isEmpty else {
            let names = Dictionary(grouping: services.values, by: \.name).sorted { $0.key < $1.key }.map { name, all in
                let accounts = all.compactMap(\.account).sorted()
                return accounts.isEmpty ? name : "\(name) (\(accounts.joined(separator: ", ")))"
            }.joined(separator: ", ")
            return .text("No tool matches. Connected services: \(names.isEmpty ? "none" : names). Try other words.", callID: call.id)
        }
        let list = found.compactMap { tools -> JSONValue? in
            guard let tool = tools.first else { return nil }
            let accounts = tools.compactMap { tool -> JSONValue? in
                guard let account = service(of: tool, in: services)?.account else { return nil }
                return ["account": .string(account), "name": .string(tool.name)]
            }
            return [
                accounts.isEmpty ? "name" : "names": accounts.isEmpty ? .string(tool.name) : .array(accounts),
                "description": .string(String(tool.description.prefix(600))), "input_schema": tool.inputSchema,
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
