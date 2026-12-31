import Foundation
import GRDB
import NocthlyCore

public struct GlossaryStore: GlossaryRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func terms(in projectID: UUID?) async throws -> [GlossaryTerm] {
        let terms = try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM term WHERE \(ProjectStore.scope) ORDER BY pk", arguments: [projectID]).map(GlossaryTerm.init(row:))
        }
        // SQLite does not know how accents sort.
        return terms.sorted { $0.term.localizedStandardCompare($1.term) == .orderedAscending }
    }

    public func save(_ term: GlossaryTerm) async throws {
        try await database.write([.glossary]) { db in
            try ProjectStore.check(term.projectID, db)
            try db.execute(sql: """
                INSERT INTO term (id, term, meaning, sounds, projectID, createdAt) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    term = excluded.term, meaning = excluded.meaning, sounds = excluded.sounds, projectID = excluded.projectID, createdAt = excluded.createdAt
                """, arguments: [
                    term.id, term.term, term.meaning, try JSONColumn.encode(term.sounds), term.projectID, term.createdAt.stored,
                ])
        }
    }

    public func delete(id: UUID) async throws {
        try await database.write([.glossary]) { try $0.execute(sql: "DELETE FROM term WHERE id = ?", arguments: [id]) }
        await database.emptyLog()
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .glossary) }
}

private extension GlossaryTerm {
    init(row: Row) throws {
        self.init(
            id: row["id"], term: row["term"], meaning: row["meaning"], sounds: try JSONColumn.decode(from: row["sounds"]),
            projectID: row["projectID"], createdAt: Date(stored: row["createdAt"])
        )
    }
}
