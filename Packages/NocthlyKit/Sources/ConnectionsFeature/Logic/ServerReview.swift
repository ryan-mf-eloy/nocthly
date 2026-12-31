import Foundation
import NocthlyCore

/// What is about to be added or changed, waiting for a yes: every command whole, and what is still missing.
nonisolated struct ServerReview: Equatable {
    struct Item: Identifiable, Equatable {
        var connection: NewConnection
        var isChosen = true
        /// The same server is already connected.
        var isKnown = false
        /// The variables the program gets. Their values are often keys.
        var variables: [CustomServerForm.Variable] = []
        /// What the server's header still needs.
        var key = ""
        var id: UUID { connection.id }

        var asksForKey: Bool { if case .header = connection.config.auth { HeaderKey(connection.secret).key.isEmpty } else { false } }
        var runs: Bool { connection.config.transport.commandLine != nil }

        /// With what was filled in here. Variables left empty are not passed on.
        var filled: NewConnection {
            var result = connection
            if case .stdio(let command, let arguments, _) = connection.config.transport {
                let environment = variables.reduce(into: [String: String]()) { all, variable in
                    let value = variable.value.isEmpty ? variable.saved ?? "" : variable.value
                    if !value.isEmpty { all[variable.name] = value }
                }
                result.config.transport = .stdio(command: command, arguments: arguments, environment: environment)
            }
            if asksForKey { result.secret = HeaderKey(key: key, others: HeaderKey(connection.secret).others).secret }
            return result
        }
    }

    var items: [Item]
    let problems: [String]

    init(_ found: ConnectionImport, existing: [ConnectionConfig] = []) {
        items = found.connections.map { connection in
            let isKnown = existing.contains { $0.id != connection.id && Self.isSame($0.transport, connection.config.transport) }
            var item = Item(connection: connection, isChosen: !isKnown, isKnown: isKnown)
            if case .stdio(_, _, let environment) = connection.config.transport {
                item.variables = environment.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
                    + (found.missing[connection.id] ?? []).map { .init(name: $0) }
            }
            return item
        }
        problems = found.problems
    }

    var chosen: [NewConnection] { items.filter(\.isChosen).map(\.filled) }
    /// A key a server cannot do without.
    var isComplete: Bool {
        !chosen.isEmpty && !items.contains { $0.isChosen && $0.asksForKey && HeaderKey($0.filled.secret).key.isEmpty }
    }

    mutating func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isChosen.toggle()
    }

    static func isSame(_ left: ConnectionTransport, _ right: ConnectionTransport) -> Bool {
        switch (left, right) {
        case (.http(let left), .http(let right)): trimmed(left) == trimmed(right)
        case (.stdio(let left, let some, _), .stdio(let right, let other, _)): left == right && some == other
        default: false
        }
    }

    private static func trimmed(_ url: URL) -> String {
        let text = url.absoluteString.lowercased()
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }
}
