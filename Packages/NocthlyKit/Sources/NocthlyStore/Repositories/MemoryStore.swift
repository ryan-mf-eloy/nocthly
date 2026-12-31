import Foundation
import GRDB
import NocthlyCore

public struct MemoryStore: MemoryRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func memories(in projectID: UUID?) async throws -> [Memory] {
        try await database.read { db in
            try Row.fetchAll(
                db, sql: "SELECT * FROM memory WHERE \(ProjectStore.scope) ORDER BY updatedAt DESC, pk DESC", arguments: [projectID]
            ).map(Memory.init(row:))
        }
    }

    public func save(_ memory: Memory) async throws {
        try await database.write([.memories]) { db in
            try ProjectStore.check(memory.projectID, db)
            try db.execute(sql: """
                INSERT INTO memory (id, text, projectID, conversationID, createdAt, updatedAt)
                VALUES (?, ?, ?, (SELECT id FROM conversation WHERE id = ?), ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    text = excluded.text, projectID = excluded.projectID, conversationID = excluded.conversationID,
                    createdAt = excluded.createdAt, updatedAt = excluded.updatedAt
                """, arguments: [
                    memory.id, memory.text, memory.projectID, memory.conversationID, memory.createdAt.stored, memory.updatedAt.stored,
                ])
        }
    }

    public func delete(id: UUID) async throws {
        try await database.write([.memories]) { try $0.execute(sql: "DELETE FROM memory WHERE id = ?", arguments: [id]) }
        await database.emptyLog()
    }

    public func deleteAll() async throws {
        try await database.write([.memories]) { try $0.execute(sql: "DELETE FROM memory") }
        await database.emptyLog()
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .memories) }
}

private extension Memory {
    init(row: Row) {
        self.init(
            id: row["id"], text: row["text"], projectID: row["projectID"], conversationID: row["conversationID"],
            createdAt: Date(stored: row["createdAt"]), updatedAt: Date(stored: row["updatedAt"])
        )
    }
}
