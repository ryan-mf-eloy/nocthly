import Foundation

public enum ToolAccess: String, Codable, Sendable, CaseIterable {
    /// Runs without asking.
    case read
    /// Creates, sends or changes something: asks first.
    case write
    /// Deletes or cannot be undone: always asks, and cannot be set to "always allow".
    case destructive
}

public enum ToolOrigin: Codable, Hashable, Sendable {
    case native
    case connection(id: UUID, toolName: String)
}

public struct ToolDescriptor: Codable, Hashable, Identifiable, Sendable {
    /// Unique across every provider. Matches `^[a-zA-Z0-9_-]{1,64}$`, which all model APIs accept.
    public var name: String
    public var title: String
    public var description: String
    public var inputSchema: JSONValue
    public var access: ToolAccess
    public var origin: ToolOrigin
    /// `ui://` resource of an MCP App that renders this tool's result.
    public var appResourceURI: String?
    /// What the server says the tool does, before trust and the person's choices turned it into `access`. Only to
    /// show it. `nil` for Nocthly's own tools.
    public var declaredAccess: ToolAccess?

    public var id: String { name }

    public init(
        name: String, title: String, description: String, inputSchema: JSONValue,
        access: ToolAccess, origin: ToolOrigin = .native, appResourceURI: String? = nil, declaredAccess: ToolAccess? = nil
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.inputSchema = inputSchema
        self.access = access
        self.origin = origin
        self.appResourceURI = appResourceURI
        self.declaredAccess = declaredAccess
    }
}

/// A source of tools: Nocthly's own, or the connected MCP servers.
public protocol ToolProvider: Sendable {
    func tools() async -> [ToolDescriptor]
    /// Runs a tool. Failures the model can react to are results with `isError`, not thrown errors.
    func call(_ call: ToolCall) async throws -> ToolResult
}

public struct ApprovalRequest: Hashable, Identifiable, Sendable {
    public var id: UUID
    public var tool: ToolDescriptor
    public var call: ToolCall
    /// Name of the service the action reaches, e.g. "Notion".
    public var destination: String
    /// Whose account of that service, when there is more than one.
    public var account: String?

    public init(id: UUID = UUID(), tool: ToolDescriptor, call: ToolCall, destination: String, account: String? = nil) {
        self.id = id
        self.tool = tool
        self.call = call
        self.destination = destination
        self.account = account
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case allowOnce, allowAlways, deny
}

/// Asks the person. Implemented by the notch UI; tests answer directly.
public protocol ApprovalRequesting: Sendable {
    func decide(_ request: ApprovalRequest) async -> ApprovalDecision
}
