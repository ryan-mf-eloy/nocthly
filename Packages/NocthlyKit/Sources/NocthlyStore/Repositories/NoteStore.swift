import Foundation
import GRDB
import NocthlyCore

public struct NoteStore: MeetingNoteCreating {
    /// More results than anyone reads, and fewer than SQLite accepts as arguments.
    private static let maximumHits = 1_000

    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func notes(in projectID: UUID?) async throws -> [Note] {
        try await database.read { db in
            let condition = projectID == nil ? "" : "WHERE projectID = ?"
            return try Row.fetchAll(
                db, sql: "SELECT * FROM note \(condition) ORDER BY isPinned DESC, updatedAt DESC, pk DESC",
                arguments: StatementArguments([projectID].compactMap { $0 })
            ).map(Note.init(row:))
        }
    }

    public func note(id: UUID) async throws -> Note? {
        try await database.read { try Note.fetch(id: id, from: $0) }
    }

    public func save(_ note: Note) async throws {
        try await database.write([.notes]) { try note.save(to: $0) }
    }

    public func create(_ note: Note) async throws {
        try await database.write([.notes]) { db in
            var note = note
            let meeting = try Row.fetchOne(db, sql: "SELECT projectID FROM meeting WHERE id = ?", arguments: [note.meetingID])
            if let meeting { note.projectID = meeting["projectID"] }
            try note.save(to: db)
        }
    }

    public func link(_ id: UUID, to event: LinkedEvent?) async throws {
        try await database.write([.notes]) { db in
            try db.execute(sql: "UPDATE note SET event = ? WHERE id = ?", arguments: [try event.map(JSONColumn.encode), id])
        }
    }

    public func delete(id: UUID) async throws {
        try await database.write([.notes]) { try $0.execute(sql: "DELETE FROM note WHERE id = ?", arguments: [id]) }
        await database.forgetWords(in: "note_search")
    }

    /// Finds notes that have every word of `query`, ignoring accents and case. Words may be incomplete.
    /// Matches in the title come first; equally good matches are ordered by last change.
    /// A snippet shows the text below the title, so it is empty for a note that is only a title.
    public func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit] {
        let query = SearchQuery(query)
        let limit = min(limit, Self.maximumHits)
        guard !query.isEmpty, limit > 0 else { return [] }
        return try await database.read { db in
            guard let pattern = query.pattern else { return try Self.notes(withSymbolsOf: query, in: projectID, limit: limit, from: db) }

            // Titles are looked up apart because bm25 gives no weight to words that most notes have.
            let best = try Int64.fetchAll(db, sql: """
                WITH hit AS MATERIALIZED (
                    SELECT rowid AS pk, bm25(note_search, 8.0, 1.0, 0.5) AS score FROM note_search WHERE note_search MATCH ?
                ), titled AS MATERIALIZED (
                    SELECT rowid AS pk FROM note_search WHERE note_search MATCH ?
                )
                SELECT hit.pk FROM hit JOIN note ON note.pk = hit.pk
                WHERE (?3 IS NULL OR note.projectID = ?3)\(query.symbolConditions(on: "note.body"))
                ORDER BY hit.pk IN titled DESC, round(hit.score, 2), note.updatedAt DESC LIMIT ?
                """, arguments: [pattern, "title : (\(pattern))", projectID] + StatementArguments(query.symbols) + [limit])
            // The unary plus keeps SQLite from running the whole match again for each row.
            let rows = try Row.fetchAll(db, sql: """
                SELECT note.*, snippet(note_search, 1, '', '', '…', 16) AS snippet
                FROM note_search CROSS JOIN note ON note.pk = note_search.rowid
                WHERE note_search MATCH ? AND +note_search.rowid IN (\(databaseQuestionMarks(count: best.count)))
                """, arguments: [pattern] + StatementArguments(best))
            let hits = Dictionary(uniqueKeysWithValues: rows.map { row -> (Int64, NoteSearchHit) in
                (row["pk"], NoteSearchHit(note: Note(row: row), snippet: row["snippet"]))
            })
            return best.compactMap { hits[$0] }
        }
    }

    private static func notes(withSymbolsOf query: SearchQuery, in projectID: UUID?, limit: Int, from db: Database) throws -> [NoteSearchHit] {
        try Row.fetchAll(
            db, sql: "SELECT * FROM note WHERE (?1 IS NULL OR projectID = ?1)\(query.symbolConditions(on: "body")) ORDER BY updatedAt DESC LIMIT ?",
            arguments: [projectID] + StatementArguments(query.symbols) + [limit]
        ).map { NoteSearchHit(note: Note(row: $0), snippet: query.excerpt(of: $0["text"])) }
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .notes) }
}

extension Note {
    init(row: Row) {
        self.init(
            id: row["id"], body: row["body"], isPinned: row["isPinned"],
            createdAt: Date(stored: row["createdAt"]), updatedAt: Date(stored: row["updatedAt"]), meetingID: row["meetingID"],
            // A label beside the text, which must come out even if this one cannot be read.
            projectID: row["projectID"], event: (row["event"] as String?).flatMap { try? JSONColumn.decode(from: $0) }
        )
    }

    static func fetch(id: UUID, from db: Database) throws -> Note? {
        try Row.fetchOne(db, sql: "SELECT * FROM note WHERE id = ?", arguments: [id]).map(Note.init(row:))
    }

    func save(to db: Database) throws {
        let plain = PlainText(markdown: body)
        let links = plain.links.filter { NoteAttachments.name(in: $0) == nil }.joined(separator: " ")
        try db.cachedStatement(sql: """
            INSERT INTO note (id, isPinned, createdAt, updatedAt, meetingID, projectID, event, body, title, text, links)
            VALUES (?, ?, ?, ?, ?, \(ProjectStore.existing), ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET
                isPinned = excluded.isPinned, createdAt = excluded.createdAt, updatedAt = excluded.updatedAt,
                meetingID = excluded.meetingID, body = excluded.body,
                title = excluded.title, text = excluded.text, links = excluded.links
            """).execute(arguments: [
                id, isPinned, createdAt.stored, updatedAt.stored, meetingID, projectID,
                try event.map(JSONColumn.encode), body, plain.title, plain.text, links,
            ])
    }
}
