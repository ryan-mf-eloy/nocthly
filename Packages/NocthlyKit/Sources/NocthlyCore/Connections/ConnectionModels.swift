import Foundation

public enum ConnectionTransport: Codable, Hashable, Sendable {
    case http(url: URL)
    case stdio(command: String, arguments: [String], environment: [String: String])
}

public enum ConnectionAuth: Codable, Hashable, Sendable {
    case none
    /// OAuth with automatic client registration.
    case oauth
    /// OAuth with the user's own client. The secret lives in the keychain.
    case oauthClient(clientID: String, scopes: [String])
    /// A token sent in a header. The value lives in the keychain.
    case header(name: String, prefix: String)
}

public enum ToolPolicy: String, Codable, Sendable { case ask, allow, block }

public struct ConnectionConfig: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Entry of the built-in catalog, e.g. "notion". `nil` for custom servers.
    public var catalogID: String?
    public var transport: ConnectionTransport
    public var auth: ConnectionAuth
    public var isEnabled: Bool
    /// Per-tool overrides, keyed by the server's tool name.
    public var policies: [String: ToolPolicy]

    public init(
        id: UUID = UUID(), name: String, catalogID: String? = nil, transport: ConnectionTransport,
        auth: ConnectionAuth = .none, isEnabled: Bool = true, policies: [String: ToolPolicy] = [:]
    ) {
        self.id = id
        self.name = name
        self.catalogID = catalogID
        self.transport = transport
        self.auth = auth
        self.isEnabled = isEnabled
        self.policies = policies
    }
}

public enum ConnectionStatus: Hashable, Sendable {
    case disconnected
    case connecting
    /// Waiting for the user to finish signing in, in the browser.
    case authorizing
    case connected(toolCount: Int)
    case failed(message: String)
}

public struct ConnectionState: Hashable, Identifiable, Sendable {
    public var config: ConnectionConfig
    public var status: ConnectionStatus
    public var tools: [ToolDescriptor]
    public var id: UUID { config.id }
    public init(config: ConnectionConfig, status: ConnectionStatus, tools: [ToolDescriptor] = []) {
        self.config = config
        self.status = status
        self.tools = tools
    }
}

public protocol ConnectionsRepository: Sendable {
    func connections() async throws -> [ConnectionConfig]
    func save(_ connection: ConnectionConfig) async throws
    func delete(id: UUID) async throws
}

public struct AppResource: Hashable, Sendable {
    public var html: String
    /// Origins the view declared for network requests and for static resources.
    public var connectDomains: [String]
    public var resourceDomains: [String]
    public var prefersBorder: Bool
    public init(html: String, connectDomains: [String] = [], resourceDomains: [String] = [], prefersBorder: Bool = true) {
        self.html = html
        self.connectDomains = connectDomains
        self.resourceDomains = resourceDomains
        self.prefersBorder = prefersBorder
    }
}

public protocol ConnectionManaging: ToolProvider {
    /// The services offered in "add connection".
    func catalog() -> [CatalogEntry]
    /// Reads the `mcpServers` JSON other apps use. Saves nothing. The error's description can be shown.
    func readImport(_ text: String) throws -> ConnectionImport
    func states() -> AsyncStream<[ConnectionState]>
    func currentStates() async -> [ConnectionState]
    /// Saves the connection and connects when enabled. `secret` goes to the keychain: `nil` keeps the saved
    /// one, an empty string deletes it.
    func save(_ config: ConnectionConfig, secret: String?) async throws
    func remove(id: UUID) async throws
    /// Connects, opening the browser to sign in when the server asks for it.
    func connect(id: UUID) async
    func disconnect(id: UUID) async
    /// The view of an MCP App.
    func appResource(uri: String, connectionID: UUID) async throws -> AppResource
    /// A tool call made by an MCP App view. Refused for tools the server does not expose to apps. Asks for
    /// approval itself when the tool needs it, so callers must not ask again.
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) async throws -> ToolResult
}
