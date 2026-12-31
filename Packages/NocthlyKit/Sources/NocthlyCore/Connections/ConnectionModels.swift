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
    /// Whose it is, as the service says: an address, a user name, a workspace. `nil` until it was found out.
    public var account: String?
    /// What tells the names of its tools from those of another account of the same service. Given once and never changed, so
    /// that an old conversation cannot reach the wrong account. `nil` in one saved before there was such a thing.
    public var toolKey: String?
    public var transport: ConnectionTransport
    public var auth: ConnectionAuth
    public var isEnabled: Bool
    /// Per-tool overrides, keyed by the server's tool name.
    public var policies: [String: ToolPolicy]

    public init(
        id: UUID = UUID(), name: String, catalogID: String? = nil, account: String? = nil, toolKey: String? = nil,
        transport: ConnectionTransport, auth: ConnectionAuth = .none, isEnabled: Bool = true, policies: [String: ToolPolicy] = [:]
    ) {
        self.id = id
        self.name = name
        self.catalogID = catalogID
        self.account = account
        self.toolKey = toolKey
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
    /// Someone signed in as if to another account, and it was this one. True until its next try to connect.
    public var wasThereAlready: Bool
    public var id: UUID { config.id }
    public init(config: ConnectionConfig, status: ConnectionStatus, tools: [ToolDescriptor] = [], wasThereAlready: Bool = false) {
        self.config = config
        self.status = status
        self.tools = tools
        self.wasThereAlready = wasThereAlready
    }
}

extension ConnectionState {
    /// The tools that work now: none while it is off or away, and never one that the person blocked.
    public var usableTools: [ToolDescriptor] {
        guard config.isEnabled, case .connected = status else { return [] }
        return tools.filter { tool in
            if case .connection(_, let name) = tool.origin { config.policies[name] != .block } else { false }
        }
    }
}

/// A tool of a connection that runs without asking, because the person chose so.
public struct AllowedTool: Hashable, Identifiable, Sendable {
    public var connection: ConnectionConfig
    /// The server's name for it, the key in `ConnectionConfig.policies`.
    public var toolName: String
    public var title: String
    public var id: String { "\(connection.id.uuidString)/\(toolName)" }
}

extension ConnectionState {
    /// The tools the person chose to always allow, by name. A connection that is off still has them, without titles.
    public var allowedTools: [AllowedTool] {
        config.policies.filter { $0.value == .allow }.keys.sorted().compactMap { name in
            let tool = tools.first { $0.origin == .connection(id: id, toolName: name) }
            // Asks every time whatever was chosen.
            guard tool?.access != .destructive else { return nil }
            return AllowedTool(connection: config, toolName: name, title: tool?.title ?? name)
        }
    }
}

public protocol ConnectionsRepository: Sendable {
    func connections() async throws -> [ConnectionConfig]
    func save(_ connection: ConnectionConfig) async throws
    func delete(id: UUID) async throws
    /// Every `toolKey` that was ever given, also to a connection that is gone: an old conversation may still name its tools.
    func usedToolKeys() async throws -> Set<String>
}

extension ConnectionsRepository {
    public func usedToolKeys() async throws -> Set<String> { Set(try await connections().compactMap(\.toolKey)) }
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
    /// Saves another account, or another service of the same company, with the OAuth client that `other` already uses.
    /// Its secret is copied in the keychain and never leaves it.
    func save(_ config: ConnectionConfig, clientOf other: UUID) async throws
    func remove(id: UUID) async throws
    /// Decides about one tool, by the server's name for it. "Always allow" is kept here, in the connection it was
    /// given to, so that it ends with that connection.
    func setPolicy(_ policy: ToolPolicy, for tool: String, of connectionID: UUID) async throws
    /// Connects, opening the browser to sign in when the server asks for it.
    func connect(id: UUID) async
    func disconnect(id: UUID) async
    /// The view of an MCP App.
    func appResource(uri: String, connectionID: UUID) async throws -> AppResource
    /// A tool call made by an MCP App view. Refused for tools the server does not expose to apps. Asks for
    /// approval itself when the tool needs it, so callers must not ask again.
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) async throws -> ToolResult
}
