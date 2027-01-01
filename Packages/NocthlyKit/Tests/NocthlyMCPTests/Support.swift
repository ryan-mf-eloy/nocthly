import Foundation
import MCP
import NocthlyCore
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

actor MemoryConnections: ConnectionsRepository {
    private(set) var saved: [ConnectionConfig]
    private var used: Set<String>
    init(_ saved: [ConnectionConfig] = [], used: Set<String> = []) {
        self.saved = saved
        self.used = used.union(saved.compactMap(\.toolKey))
    }

    func connections() -> [ConnectionConfig] { saved }
    func usedToolKeys() -> Set<String> { used }
    func save(_ connection: ConnectionConfig) {
        if let key = connection.toolKey { used.insert(key) }
        if let index = saved.firstIndex(where: { $0.id == connection.id }) {
            saved[index] = connection
        } else {
            saved.append(connection)
        }
    }
    func delete(id: UUID) { saved.removeAll { $0.id == id } }
}

final class Approvals: ApprovalRequesting {
    let asked = MutexBox<[ApprovalRequest]>([])
    private let answer: ApprovalDecision
    init(_ answer: ApprovalDecision) { self.answer = answer }

    func decide(_ request: ApprovalRequest) async -> ApprovalDecision {
        asked.withLock { $0.append(request) }
        return answer
    }
}

/// A server in this process. Each link starts a new session of it.
actor FakeService {
    var tools: [Tool]
    private let onCall: @Sendable (CallTool.Parameters) async throws -> CallTool.Result
    private let views: [UIResource]
    private var servers: [Server] = []
    private(set) var links = 0
    private var failures: [any Error] = []

    init(
        _ tools: [Tool], views: [UIResource] = [],
        onCall: @escaping @Sendable (CallTool.Parameters) async throws -> CallTool.Result = { .init(content: [.text("ran \($0.name)")]) }
    ) {
        self.tools = tools
        self.views = views
        self.onCall = onCall
    }

    /// The next links fail with these, one each.
    func failNext(_ errors: [any Error]) { failures = errors }

    func link() async throws -> ServerLink {
        links += 1
        if !failures.isEmpty { throw failures.removeFirst() }
        let (client, transport) = InMemoryTransport.makePair()
        let server = Server(name: "fake", version: "1", capabilities: [.tools(listChanged: true)])
        if !views.isEmpty { await server.serveAppResources(views) }
        await server.setHandler(for: ListTools.self) { [self] _, _ in ListTools.Result(tools: await tools) }
        await server.setHandler(for: CallTool.self) { [onCall] params, _ in try await onCall(params) }
        try await server.start(transport: transport)
        servers.append(server)
        return ServerLink(transport: client)
    }

    func change(_ tools: [Tool]) async throws {
        self.tools = tools
        for server in servers { try? await server.notify(ToolListChangedNotification.message()) }
    }

    func drop() async {
        let old = servers
        servers = []
        for server in old { await server.stop() }
    }
}

extension LinkOpener {
    static func fake(_ service: FakeService) -> LinkOpener { LinkOpener { _ in try await service.link() } }
}

struct Harness {
    var manager: ConnectionManager
    var repository: MemoryConnections
    var secrets: InMemorySecretStore
    var approvals: Approvals

    init(
        _ configs: [ConnectionConfig] = [], opener: LinkOpener, approval: ApprovalDecision = .allowOnce,
        reserved: Set<String> = [], attempts: Int = 5, accepts: Bool = true, repository: MemoryConnections? = nil,
        secrets: InMemorySecretStore = InMemorySecretStore(), keychain: (any SecretStore)? = nil, registration: ServiceRegistration = .init(), openURL: @escaping @Sendable (URL) async -> Void = { _ in }
    ) {
        let repository = repository ?? MemoryConnections(configs)
        self.repository = repository
        self.secrets = secrets
        approvals = Approvals(approval)
        manager = ConnectionManager(
            repository: repository, secrets: keychain ?? secrets, approvals: approvals, reservedToolNames: reserved, registration: registration,
            confirmCertificate: { _ in accepts }, openURL: openURL, opener: opener,
            retry: .init(attempts: attempts, delay: { _ in .milliseconds(1) })
        )
    }

    /// Waits for the state of the first connection, or of `id`, to satisfy `isDone`.
    @discardableResult
    func wait(_ id: UUID? = nil, until isDone: @escaping @Sendable (ConnectionState) -> Bool) async -> ConnectionState? {
        let states = manager.states()
        return await withTaskGroup(of: ConnectionState?.self) { group in
            group.addTask {
                for await list in states {
                    if let state = list.first(where: { id == nil || $0.id == id }), isDone(state) { return state }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }
}

extension ConnectionStatus {
    var isConnected: Bool { if case .connected = self { true } else { false } }
    var failure: String? { if case .failed(let message) = self { message } else { nil } }
}

extension ConnectionConfig {
    static func custom(_ name: String = "Acme", policies: [String: ToolPolicy] = [:]) -> ConnectionConfig {
        ConnectionConfig(name: name, transport: .http(url: URL(string: "https://mcp.acme.test/mcp")!), policies: policies)
    }

    /// With a token where the service takes one, which needs nothing else.
    static func service(_ id: String) -> ConnectionConfig {
        var entry = ConnectionCatalog.entry(id: id)!
        entry = entry.ways.first { $0.signIn == .token } ?? entry
        return ConnectionConfig(name: entry.name, catalogID: id, transport: entry.transport, auth: entry.auth)
    }
}

extension Tool {
    static func fake(_ name: String, readOnly: Bool? = nil, destructive: Bool? = nil) -> Tool {
        Tool(name: name, annotations: .init(readOnlyHint: readOnly, destructiveHint: destructive))
    }
}

func fixture(_ name: String) throws -> String {
    let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)
    return try String(contentsOf: url ?? Bundle.module.bundleURL.appending(path: "Fixtures/\(name)"), encoding: .utf8)
}

// MARK: HTTP

struct StubRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data

    var form: [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = String(decoding: body, as: UTF8.self).replacingOccurrences(of: "+", with: "%20")
        return (components.queryItems ?? []).reduce(into: [:]) { $0[$1.name] = $1.value }
    }
}

struct StubResponse: Sendable {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()

    static func json(_ value: JSONValue, status: Int = 200) -> StubResponse {
        StubResponse(status: status, headers: ["Content-Type": "application/json"], body: Data(value.jsonString.utf8))
    }
    static func status(_ status: Int, headers: [String: String] = [:]) -> StubResponse {
        StubResponse(status: status, headers: headers)
    }
}

/// Answers requests to the hosts in `services`, in this process.
final class StubProtocol: URLProtocol {
    static let services = MutexBox<[String: @Sendable (StubRequest) -> StubResponse]>([:])
    private let isStopped = MutexBox(false)

    /// Carries the protocol to the queue that answers. It is used on one thread at a time.
    private struct Box: @unchecked Sendable { let source: StubProtocol }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host.map { host in services.withLock { $0[host] != nil } } ?? false
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let answer = Self.services.withLock({ $0[host] }) else { return }
        let response = answer(StubRequest(
            method: request.httpMethod ?? "GET", url: url, headers: request.allHTTPHeaderFields ?? [:], body: Self.body(request)
        ))
        guard let head = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)
        else { return }
        let box = Box(source: self)
        let deliver = { @Sendable in
            let source = box.source
            for step in 0..<3 where !source.isStopped.withLock({ $0 }) {
                switch step {
                case 0: source.client?.urlProtocol(source, didReceive: head, cacheStoragePolicy: .notAllowed)
                case 1: if !response.body.isEmpty { source.client?.urlProtocol(source, didLoad: response.body) }
                default: source.client?.urlProtocolDidFinishLoading(source)
                }
            }
        }
        #if canImport(FoundationNetworking)
        // swift-corelibs-foundation keeps its task registry on this queue, and traps when it is used from another.
        Self.queue(of: task).async(execute: deliver)
        #else
        deliver()
        #endif
    }

    override func stopLoading() { isStopped.withLock { $0 = true } }

    private static func body(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return data
    }

    #if canImport(FoundationNetworking)
    private static func queue(of task: URLSessionTask?) -> DispatchQueue {
        var mirror = task.map { Mirror(reflecting: $0) }
        while let current = mirror {
            if let queue = current.children.first(where: { $0.label == "workQueue" })?.value as? DispatchQueue { return queue }
            mirror = current.superclassMirror
        }
        return .global()
    }
    #endif
}
