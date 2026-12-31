import NocthlyCore

/// A tool that runs without asking, because the person chose so.
nonisolated struct AllowedAction: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    /// Where the tool comes from, e.g. "Notion".
    var source: String
    var serviceID: String?
    /// Whose policy it is; `nil` for Nocthly's own tools, which are in the settings.
    var ofConnection: AllowedTool?

    /// One of Nocthly's own. Only its name is stored.
    init(native name: String) {
        let (title, serviceID): (String, String?) = switch name {
        case "notes_create": (L("Criar nota", "Create note"), "notes")
        case "notes_update": (L("Editar nota", "Edit note"), "notes")
        case "event_create": (L("Criar evento", "Create event"), "calendar")
        case "reminder_create": (L("Criar lembrete", "Create reminder"), "calendar")
        case "screen_capture": (L("Ver a tela", "See the screen"), "captures")
        default: (Self.words(of: name), nil)
        }
        self.init(id: name, title: title, source: "Nocthly", serviceID: serviceID)
    }

    /// - Parameter source: the service, and which account of it when there are more.
    init(_ tool: AllowedTool, source: String) {
        self.init(
            id: tool.id, title: tool.title == tool.toolName ? Self.words(of: tool.toolName) : tool.title,
            source: source, serviceID: tool.connection.catalogID, ofConnection: tool
        )
    }

    /// "create_issue" → "Create issue": a connection that is off has only the names its tools have for programs.
    private static func words(of name: String) -> String {
        let words = name.replacing("_", with: " ").replacing("-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private init(id: String, title: String, source: String, serviceID: String?, ofConnection: AllowedTool? = nil) {
        self.id = id
        self.title = title
        self.source = source
        self.serviceID = serviceID
        self.ofConnection = ofConnection
    }
}
