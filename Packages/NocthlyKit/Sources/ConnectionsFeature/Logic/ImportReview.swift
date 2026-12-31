import Foundation
import NocthlyCore

/// What was found in a pasted configuration, before anything is saved.
nonisolated struct ImportReview: Equatable {
    struct Item: Identifiable, Equatable {
        var connection: NewConnection
        var isChosen: Bool
        /// The same server is already connected.
        var isKnown: Bool
        var id: UUID { connection.id }
    }

    var items: [Item]
    let problems: [String]

    init(_ found: ConnectionImport, existing: [ConnectionConfig]) {
        items = found.connections.map { connection in
            let isKnown = existing.contains { Self.isSame($0.transport, connection.config.transport) }
            return Item(connection: connection, isChosen: !isKnown, isKnown: isKnown)
        }
        problems = found.problems
    }

    var chosen: [NewConnection] { items.filter(\.isChosen).map(\.connection) }

    mutating func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isChosen.toggle()
    }

    private static func isSame(_ left: ConnectionTransport, _ right: ConnectionTransport) -> Bool {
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
