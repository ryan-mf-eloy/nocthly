import Foundation
import NocthlyCore

/// Connections that live in memory, for the scenes and the tests. Nothing leaves the process.
final nonisolated class SampleConnections: ConnectionManaging {
    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    private let items: MutexBox<[ConnectionState]>
    private let saves = MutexBox<[NewConnection]>([])
    private let broadcaster = ChangeBroadcaster<[ConnectionState]>()
    private let answer: ConnectionStatus
    private let refusal: String?
    private let found: ConnectionImport
    private let isSilent: Bool

    /// - Parameters:
    ///   - answer: what happens to a connection that is saved or asked to connect.
    ///   - refusal: makes every save fail.
    ///   - found: what is read from any pasted text.
    ///   - isSilent: never tells the states, as while they load.
    init(
        _ states: [ConnectionState] = [], answer: ConnectionStatus = .connected(toolCount: 0), refusal: String? = nil,
        found: ConnectionImport = ConnectionImport(connections: []), isSilent: Bool = false
    ) {
        items = MutexBox(states)
        self.answer = answer
        self.refusal = refusal
        self.found = found
        self.isSilent = isSilent
    }

    /// Everything that was saved, in order.
    var saved: [NewConnection] { saves.withLock { $0 } }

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
    func readImport(_ text: String) throws -> ConnectionImport {
        guard text.contains("{") else { throw Failure(errorDescription: L("Isto não é um JSON.", "This is not JSON.")) }
        return found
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

    func remove(id: UUID) { update { $0.removeAll { $0.id == id } } }
    func connect(id: UUID) { set(answer, for: id) }
    func disconnect(id: UUID) { set(.disconnected, for: id) }
    func appResource(uri: String, connectionID: UUID) -> AppResource { AppResource(html: "") }
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) -> ToolResult { .text("", callID: "app") }
    func tools() -> [ToolDescriptor] { items.withLock { $0.flatMap(\.tools) } }
    func call(_ call: ToolCall) -> ToolResult { .text("", callID: call.id) }
}
