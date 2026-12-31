import Foundation
import GRDB
import NocthlyCore

public struct ConnectionStore: ConnectionsRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    /// In the order they were added.
    public func connections() async throws -> [ConnectionConfig] {
        try await database.read { try Row.fetchAll($0, sql: "SELECT * FROM connection ORDER BY pk").map(ConnectionConfig.init(row:)) }
    }

    public func save(_ connection: ConnectionConfig) async throws {
        try await database.write([]) { db in
            try db.execute(sql: """
                INSERT INTO connection (id, name, catalogID, account, toolKey, transport, auth, isEnabled, policies) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    name = excluded.name, catalogID = excluded.catalogID, account = excluded.account, toolKey = excluded.toolKey, transport = excluded.transport,
                    auth = excluded.auth, isEnabled = excluded.isEnabled, policies = excluded.policies
                """, arguments: [
                    connection.id, connection.name, connection.catalogID, connection.account, connection.toolKey, try JSONColumn.encode(connection.transport),
                    try JSONColumn.encode(connection.auth), connection.isEnabled, try JSONColumn.encode(connection.policies),
                ])
            if let key = connection.toolKey { try db.execute(sql: "INSERT OR IGNORE INTO used_tool_key (key) VALUES (?)", arguments: [key]) }
        }
    }

    public func usedToolKeys() async throws -> Set<String> {
        try await database.read { try Set(String.fetchAll($0, sql: "SELECT key FROM used_tool_key")) }
    }

    public func delete(id: UUID) async throws {
        try await database.write([]) { try $0.execute(sql: "DELETE FROM connection WHERE id = ?", arguments: [id]) }
    }
}

private extension ConnectionConfig {
    init(row: Row) throws {
        self.init(
            id: row["id"], name: row["name"], catalogID: row["catalogID"], account: row["account"], toolKey: row["toolKey"],
            transport: try JSONColumn.decode(from: row["transport"]), auth: try JSONColumn.decode(from: row["auth"]),
            isEnabled: row["isEnabled"], policies: try JSONColumn.decode(from: row["policies"])
        )
    }
}
