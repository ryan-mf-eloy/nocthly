import Foundation
import MCP
import NocthlyCore

/// Names, access and policies of the tools that come from servers. Pure, so the table can be tested.
enum ToolRules {
    static let nameLimit = 64

    // MARK: Names

    /// The prefix of a connection's tools: the catalog id, or its name in letters any model accepts.
    static func service(of config: ConnectionConfig) -> String {
        let slug = slug(config.catalogID ?? config.name)
        return slug.isEmpty ? "mcp" : slug
    }

    /// Ends the key of a connection from before each account had a prefix of its own. Its tools share the prefix of an
    /// older connection, and always have the hash.
    private static let sharedMark: Character = "*"

    /// The `toolKey` of a new connection: the name of the service, with a number when it was ever given to another one.
    static func newKey(for config: ConnectionConfig, isTaken: (String) -> Bool) -> String {
        let service = service(of: config)
        guard isTaken(service) else { return service }
        var number = 2
        while isTaken("\(service)-\(number)") { number += 1 }
        return "\(service)-\(number)"
    }

    /// The keys that keep the names of connections saved without one, which came from their order.
    static func keys(ofSaved configs: [ConnectionConfig]) -> [UUID: String] {
        var taken = Set(configs.compactMap(\.toolKey))
        return configs.reduce(into: [:]) { keys, config in
            guard config.toolKey == nil else { return }
            let service = service(of: config)
            keys[config.id] = taken.insert(service).inserted ? service : service + String(sharedMark)
        }
    }

    /// `<key>_<tool>`. When `isTaken`, or when cutting it would lose the end, a hash of the connection and the tool keeps
    /// it unique and the same on every launch.
    static func name(key: String, tool: String, connectionID: UUID, isTaken: (String) -> Bool) -> String {
        let isShared = key.last == sharedMark
        let full = key.prefix { $0 != sharedMark } + "_" + allowed(tool)
        if !isShared, full.count <= nameLimit, !isTaken(full) { return full }
        var attempt = 0
        while true {
            let suffix = "_" + hash("\(connectionID.uuidString)/\(tool)" + (attempt == 0 ? "" : "/\(attempt)"))
            let candidate = String(full.prefix(nameLimit - suffix.count)) + suffix
            if !isTaken(candidate) { return candidate }
            attempt += 1
        }
    }

    private static func slug(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let dashed = allowed(plain.lowercased(), other: "-")
        return dashed.split(whereSeparator: { $0 == "-" || $0 == "_" }).joined(separator: "-").prefixString(32)
    }

    private static func allowed(_ text: String, other: Character = "_") -> String {
        String(text.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : other })
    }

    /// FNV-1a, 32 bits: `Hasher` changes on every launch.
    static func hash(_ text: String) -> String {
        let value = text.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 8 - digits.count) + digits
    }

    // MARK: Access

    /// What the server says about a tool. A tool said to destroy counts as such whatever else it claims.
    static func annotated(_ annotations: Tool.Annotations) -> ToolAccess {
        if annotations.destructiveHint == true { return .destructive }
        return annotations.readOnlyHint == true ? .read : .write
    }

    /// What a tool does, for whoever decides whether to ask. `nil` when the person blocked it.
    ///
    /// The word of a server that is not in the catalog counts only when it makes the tool more dangerous. A tool the
    /// person allowed still says that it changes things: it runs without asking, but not where only reading is safe.
    static func access(annotated: ToolAccess, policy: ToolPolicy?, isTrusted: Bool) -> ToolAccess? {
        switch (policy, annotated) {
        case (.block, _): nil
        case (_, .destructive): .destructive
        case (.allow, let annotated): annotated
        case (.ask, _): .write
        case (nil, .read): isTrusted ? .read : .write
        case (nil, .write): .write
        }
    }
}

extension String {
    fileprivate func prefixString(_ count: Int) -> String {
        var text = String(prefix(count))
        while text.hasSuffix("-") { text.removeLast() }
        return text
    }
}

/// A server's tool as the rest of the app sees it.
struct ServerTool: Hashable, Sendable {
    /// The name on the server, which can have characters models do not accept.
    var name: String
    var title: String
    var description: String
    var inputSchema: JSONValue
    var annotated: ToolAccess
    var appResourceURI: String?
    var isVisibleToModel: Bool
    var isCallableFromApp: Bool

    init(_ tool: Tool) {
        name = tool.name
        let title = tool.title ?? tool.annotations.title ?? ""
        self.title = title.isEmpty ? Self.readable(tool.name) : title
        description = tool.description ?? ""
        let schema = JSONValue(tool.inputSchema)
        // Providers reject a schema that is not an object.
        inputSchema = schema.objectValue == nil ? ["type": "object", "properties": [:]] : SchemaReader.standalone(schema)
        annotated = ToolRules.annotated(tool.annotations)
        appResourceURI = tool.ui?.resourceURI
        isVisibleToModel = tool.isVisibleToModel
        isCallableFromApp = tool.isCallableFromApp
    }

    /// `list_recent_files` → `List recent files`.
    static func readable(_ name: String) -> String {
        let words = name.split(whereSeparator: { "_-./ ".contains($0) }).joined(separator: " ")
        guard let first = words.first else { return name }
        return first.uppercased() + words.dropFirst()
    }
}
