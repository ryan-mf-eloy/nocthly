import NocthlyCore

/// Readable names for the tools the person chose to always allow. Only the tool's identifier is stored.
nonisolated struct ToolNames: Sendable {
    struct Entry: Equatable, Sendable {
        var title: String
        /// Where the tool comes from, e.g. "Notion".
        var source: String
        var serviceID: String?
    }

    private var known: [String: Entry]
    private let connections: [ConnectionConfig]

    /// - Parameter connections: tells the names and the service of the tools of each connection.
    init(connections: [ConnectionState] = []) {
        known = Self.native
        self.connections = connections.map(\.config)
        for state in connections {
            for tool in state.tools {
                known[tool.name] = Entry(title: tool.title, source: state.config.name, serviceID: state.config.catalogID)
            }
        }
    }

    /// One of Nocthly's own tools, not a connection's.
    static func isNative(_ name: String) -> Bool { native[name] != nil }

    subscript(name: String) -> Entry {
        if let entry = known[name] { return entry }
        // A connection that is off does not list its tools, but their names start with its own.
        let owner = connections.first { name.lowercased().hasPrefix(Self.prefix(of: $0) + "_") }
        return Entry(
            title: name.replacing("_", with: " ").replacing("-", with: " "),
            source: owner?.name ?? L("Conexão removida", "Removed connection"), serviceID: owner?.catalogID
        )
    }

    private static func prefix(of config: ConnectionConfig) -> String {
        (config.catalogID ?? config.name)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }

    private static var native: [String: Entry] {
        [
            "notes_create": Entry(title: L("Criar nota", "Create note"), source: "Nocthly", serviceID: "notes"),
            "notes_update": Entry(title: L("Editar nota", "Edit note"), source: "Nocthly", serviceID: "notes"),
            "reminder_create": Entry(title: L("Criar lembrete", "Create reminder"), source: "Nocthly", serviceID: "calendar"),
            "screen_capture": Entry(title: L("Ver a tela", "See the screen"), source: "Nocthly", serviceID: "captures"),
        ]
    }
}
