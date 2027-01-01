import Foundation
import NocthlyCore

/// Where a tool acts, as shown beside it.
nonisolated struct ToolService: Hashable, Sendable {
    var name: String
    /// A catalogue id, or one of Nocthly's own screens.
    var iconID: String?
    /// Which of the accounts of the service, when there is more than one.
    var account: String?
}

/// Something the assistant did or is doing, and how it went.
nonisolated struct ToolActivity: Hashable, Identifiable, Sendable {
    enum State: Hashable, Sendable {
        case running
        /// The person has to allow it first.
        case waiting
        case done, failed, notAllowed, cancelled
    }

    /// The id of the call.
    let id: String
    /// What runs, even when the model reached it through another tool.
    var name: String
    var arguments: JSONValue
    var title: String
    var service: ToolService
    var schema: JSONValue = .null
    var state = State.running
    var result: ToolResult?
    var widget: WidgetModel?
    private(set) var finishedAt: Date?

    var isActive: Bool { state == .running || state == .waiting }

    /// What it did to what the assistant remembers.
    var memoryChange: MemoryChange? { result.flatMap(MemoryChange.init) }

    /// The one argument that tells this call from another: a search, a title, an address.
    var detail: String? { ToolText.mainValue(of: arguments) }

    mutating func finish(with result: ToolResult, widget: WidgetModel?, at date: Date?) {
        self.result = result
        finishedAt = date
        self.widget = widget
        state = Self.state(of: result)
    }

    static func state(of result: ToolResult) -> State {
        switch result.interruption {
        case .notAllowed: .notAllowed
        case .cancelled: .cancelled
        case nil: result.isError ? .failed : .done
        }
    }
}

/// The names of the tools and services there are, to describe calls that come without them.
nonisolated struct ToolCatalog: Sendable {
    /// Run other tools: what they run is shown instead.
    private static let wrapper = "use_tool"
    /// A step of the machinery. It says nothing to the person.
    private static let hidden: Set<String> = ["find_tools"]

    private var tools: [String: ToolDescriptor] = [:]
    private var services: [UUID: ToolService] = [:]

    init(states: [ConnectionState] = [], entries: [CatalogEntry] = []) {
        let accounts = ServiceAccounts(states.map(\.config), catalog: entries)
        for state in states {
            services[state.id] = ToolService(
                name: ServiceName.localized(accounts.service(of: state.config), id: state.config.catalogID), iconID: state.config.catalogID, account: accounts.label(of: state.id)
            )
            for tool in state.tools { tools[tool.name] = tool }
        }
    }

    func tool(named name: String) -> ToolDescriptor? { tools[name] }

    /// `nil` for calls that are not worth showing.
    func activity(for call: ToolCall, tool: ToolDescriptor? = nil) -> ToolActivity? {
        var name = call.name, arguments = call.arguments
        if name == Self.wrapper, let inner = arguments["name"]?.stringValue {
            name = inner
            arguments = arguments["arguments"] ?? .object([:])
        }
        guard !Self.hidden.contains(name) else { return nil }
        let known = tool ?? tools[name]
        let title = known.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? ToolText.nativeTitle(of: name) ?? ToolText.humanized(name)
        return ToolActivity(
            id: call.id, name: name, arguments: arguments, title: title, service: service(of: known, name: name),
            schema: known?.inputSchema ?? .null
        )
    }

    func service(of request: ApprovalRequest) -> ToolService {
        var service = service(of: request.tool, name: request.tool.name)
        if !request.destination.isEmpty { service.name = request.destination }
        service.account = request.account
        return service
    }

    private func service(of tool: ToolDescriptor?, name: String) -> ToolService {
        if case .connection(let id, _) = tool?.origin { return services[id] ?? ToolService(name: L("Serviço conectado", "Connected service")) }
        return switch name.prefix(while: { $0 != "_" }) {
        case "notes": ToolService(name: L("Notas", "Notes"), iconID: "notes")
        case "meetings", "meeting": ToolService(name: L("Reuniões", "Meetings"), iconID: "meetings")
        case "calendar": ToolService(name: L("Calendário", "Calendar"), iconID: "calendar")
        case "reminder": ToolService(name: L("Lembretes", "Reminders"), iconID: "reminders")
        case "screen": ToolService(name: L("Tela", "Screen"), iconID: "captures")
        case "knowledge": ToolService(name: L("Conhecimento", "Knowledge"), iconID: "knowledge")
        case "skill": ToolService(name: L("Skills", "Skills"), iconID: "skills")
        case "memory": ToolService(name: L("Memória", "Memory"), iconID: "memory")
        // From a service that is no longer connected.
        default: ToolService(name: ToolText.humanized(String(name.prefix { $0 != "_" })))
        }
    }
}
