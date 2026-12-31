import Foundation
import NocthlyCore

/// Connections that live in memory, for the scenes and the tests. Nothing leaves the process.
final nonisolated class SampleConnections: ConnectionManaging {
    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    private let items: MutexBox<[ConnectionState]>
    private let saves = MutexBox<[NewConnection]>([])
    private let lenders = MutexBox<[UUID]>([])
    private let broadcaster = ChangeBroadcaster<[ConnectionState]>()
    private let answer: ConnectionStatus
    private let refusal: String?
    private let found: ConnectionImport?
    private let isSilent: Bool

    /// - Parameters:
    ///   - answer: what happens to a connection that is saved or asked to connect.
    ///   - refusal: makes every save fail.
    ///   - found: what is read from any JSON, instead of what is in it.
    ///   - isSilent: never tells the states, as while they load.
    init(
        _ states: [ConnectionState] = [], answer: ConnectionStatus = .connected(toolCount: 0), refusal: String? = nil,
        found: ConnectionImport? = nil, isSilent: Bool = false
    ) {
        items = MutexBox(states)
        self.answer = answer
        self.refusal = refusal
        self.found = found
        self.isSilent = isSilent
    }

    /// Everything that was saved, in order.
    var saved: [NewConnection] { saves.withLock { $0 } }

    /// Whose app served the ones that had nothing to paste, in order.
    var lent: [UUID] { lenders.withLock { $0 } }

    func set(_ status: ConnectionStatus, for id: UUID) {
        update { list in
            if let index = list.firstIndex(where: { $0.id == id }) { list[index].status = status }
        }
    }

    private func update(_ body: (inout [ConnectionState]) -> Void) {
        items.withLock { body(&$0) }
        broadcaster.send(items.withLock { $0 })
    }

    func catalog() -> [CatalogEntry] { SampleCatalog.entries }

    /// The plain cases of the real reader, which lives in a module this one cannot see.
    func readImport(_ text: String) throws -> ConnectionImport {
        if let found { return found }
        let root = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        guard let servers = (root?["mcpServers"] ?? root)?.objectValue else {
            throw Failure(errorDescription: L("Isto não é um JSON válido.", "This is not valid JSON."))
        }
        return ConnectionImport(connections: servers.sorted { $0.key < $1.key }.compactMap { name, server in
            if let command = server["command"]?.stringValue {
                let environment = server["env"]?.objectValue?.compactMapValues(\.stringValue) ?? [:]
                return NewConnection(config: ConnectionConfig(name: name, transport: .stdio(
                    command: command, arguments: server["args"]?.arrayValue?.compactMap(\.stringValue) ?? [], environment: environment
                )))
            }
            guard let url = server["url"]?.stringValue.flatMap(URL.init(string:)) else { return nil }
            let entry = SampleCatalog.entries.first { $0.transport == .http(url: url) }
            return NewConnection(config: ConnectionConfig(name: name, catalogID: entry?.id, transport: .http(url: url), auth: .oauth))
        })
    }

    func states() -> AsyncStream<[ConnectionState]> {
        isSilent ? broadcaster.stream() : broadcaster.stream(startingWith: items.withLock { $0 })
    }

    func currentStates() -> [ConnectionState] { items.withLock { $0 } }

    func save(_ config: ConnectionConfig, secret: String?) throws {
        if let refusal { throw Failure(errorDescription: refusal) }
        saves.withLock { $0.append(NewConnection(config: config, secret: secret)) }
        update { list in
            guard let index = list.firstIndex(where: { $0.id == config.id }) else {
                return list.append(ConnectionState(config: config, status: config.isEnabled ? answer : .disconnected))
            }
            let old = list[index].config
            list[index].config = config
            if !config.isEnabled {
                list[index].status = .disconnected
            } else if !old.isEnabled || old.auth != config.auth || old.transport != config.transport || secret != nil {
                list[index].status = answer
            }
        }
    }

    /// The secret stays where the secrets are, so it is not among what was saved.
    func save(_ config: ConnectionConfig, clientOf other: UUID) throws {
        lenders.withLock { $0.append(other) }
        try save(config, secret: nil)
    }

    /// The account someone signed in to belongs to `other`: the new connection leaves, as the real manager does it.
    func hand(_ id: UUID, over other: UUID) {
        update { list in
            list.removeAll { $0.id == id }
            if let index = list.firstIndex(where: { $0.id == other }) { list[index].wasThereAlready = true }
        }
    }

    func remove(id: UUID) { update { $0.removeAll { $0.id == id } } }
    func connect(id: UUID) { set(answer, for: id) }
    func disconnect(id: UUID) { set(.disconnected, for: id) }
    func appResource(uri: String, connectionID: UUID) -> AppResource { AppResource(html: "") }
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) -> ToolResult { .text("", callID: "app") }
    func tools() -> [ToolDescriptor] { items.withLock { $0.flatMap(\.tools) } }
    func call(_ call: ToolCall) -> ToolResult { .text("", callID: call.id) }
}

/// A clipboard with something in it, that nobody reads by accident.
struct SampleClipboard: ClipboardReading {
    var content: String?
    var isReadable = true

    func offer() -> ClipboardOffer? { content.map { isReadable ? .text($0) : .unread } }
    func text() -> String? { content }
}
