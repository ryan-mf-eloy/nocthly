import Foundation
import GRDB
import NocthlyCore

public struct ProjectStore: ProjectsRepository {
    /// For the values of an insert: the project, or none if it was deleted meanwhile. What is being saved matters more.
    static let existing = "(SELECT id FROM project WHERE id = ?)"
    /// Of what belongs to a project or to everywhere. With `nil` it is all there is.
    static let scope = "(?1 IS NULL OR projectID IS NULL OR projectID = ?1)"

    /// What the assistant knows of a project leaves with it. It must not become something for everywhere because it came late.
    static func check(_ projectID: UUID?, _ db: Database) throws {
        guard let projectID else { return }
        guard try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM project WHERE id = ?)", arguments: [projectID]) == true else {
            throw StoreError.projectNotFound
        }
    }

    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func projects() async throws -> [Project] {
        let all = try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM project ORDER BY isArchived, pk").map(Project.init(row:))
        }
        // SQLite does not know how accents sort.
        return all.sorted { ($0.isArchived ? 1 : 0, $0.name.folded) < ($1.isArchived ? 1 : 0, $1.name.folded) }
    }

    public func project(id: UUID) async throws -> Project? {
        try await database.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM project WHERE id = ?", arguments: [id]).map(Project.init(row:))
        }
    }

    public func save(_ project: Project) async throws {
        try await database.write([.projects]) { db in
            try db.execute(sql: """
                INSERT INTO project (id, name, symbol, colorHex, context, connections, isArchived, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    name = excluded.name, symbol = excluded.symbol, colorHex = excluded.colorHex, context = excluded.context,
                    connections = excluded.connections, isArchived = excluded.isArchived,
                    createdAt = excluded.createdAt, updatedAt = excluded.updatedAt
                """, arguments: [
                    project.id, project.name, project.symbol, project.colorHex, project.context,
                    try project.connections.map(JSONColumn.encode), project.isArchived,
                    project.createdAt.stored, project.updatedAt.stored,
                ])
        }
    }

    public func delete(id: UUID) async throws {
        let hadKnowledge = try await database.write([.projects, .notes, .meetings, .conversations, .glossary, .memories, .knowledge]) { db in
            let hadKnowledge = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM knowledge WHERE projectID = ?)", arguments: [id]) == true
            // Without the project the assistant would reach everything, in a session that thinks it still cannot.
            try db.execute(sql: "UPDATE conversation SET backendSessionID = NULL WHERE projectID = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM project WHERE id = ?", arguments: [id])
            return hadKnowledge
        }
        if hadKnowledge { await database.forgetWords(in: "passage_search") } else { await database.emptyLog() }
    }

    static let items = """
        SELECT 'meeting' AS kind, id, title, startedAt AS date FROM meeting WHERE projectID = ?1
        UNION ALL SELECT 'note', id, title, updatedAt FROM note WHERE projectID = ?1
        UNION ALL SELECT 'conversation', id, title, updatedAt FROM conversation WHERE projectID = ?1
        ORDER BY date DESC LIMIT ?2
        """

    public func items(in projectID: UUID, limit: Int) async throws -> [ProjectItem] {
        try await database.read { db in
            try Row.fetchAll(db, sql: Self.items, arguments: [projectID, max(limit, 0)]).map { row in
                let id: UUID = row["id"], title: String = row["title"]
                let (item, unnamed): (ProjectItemID, String) = switch row["kind"] as String {
                case "meeting": (.meeting(id), L("Reunião", "Meeting"))
                case "note": (.note(id), L("Nota sem título", "Untitled note"))
                default: (.conversation(id), L("Conversa", "Conversation"))
                }
                return ProjectItem(id: item, title: title.isEmpty ? unnamed : title, date: Date(stored: row["date"]))
            }
        }
    }

    public func assign(_ item: ProjectItemID, to projectID: UUID?) async throws { _ = try await move(item, to: projectID) }

    public func move(_ item: ProjectItemID, to projectID: UUID?) async throws -> [ProjectItemID] {
        try await database.write(Self.areas(of: [item])) { db in
            var gone: [ProjectItemID] = []
            if case .meeting(let id) = item {
                // Its note is about it, summary included. One that was put in another place stays there.
                let notes = try UUID.fetchAll(db, sql: """
                    SELECT note.id FROM note JOIN meeting ON meeting.id = note.meetingID AND meeting.projectID IS note.projectID WHERE meeting.id = ?
                    """, arguments: [id])
                gone = notes.map { .note($0) }
            }
            gone.insert(item, at: 0)
            for item in gone { try Self.put(item, in: projectID, db) }
            return gone
        }
    }

    public func putBack(_ items: [ProjectItemID], in projectID: UUID?, from current: UUID?) async throws {
        try await database.write(Self.areas(of: items)) { db in
            for item in items { try Self.put(item, in: projectID, onlyFrom: .some(current), db) }
        }
    }

    /// - Parameter place: `nil` takes it from anywhere.
    private static func put(_ item: ProjectItemID, in projectID: UUID?, onlyFrom place: UUID?? = nil, _ db: Database) throws {
        let (table, id) = item.row
        let session = table == "conversation" ? "backendSessionID = NULL, " : ""
        var sql = "UPDATE \(table) SET \(session)projectID = \(existing) WHERE id = ? AND projectID IS NOT ?"
        var arguments: StatementArguments = [projectID, id, projectID]
        if let place {
            sql += " AND projectID IS ?"
            arguments += [place]
        }
        try db.execute(sql: sql, arguments: arguments)
    }

    private static func areas(of items: [ProjectItemID]) -> Set<NocthlyDatabase.Area> {
        items.reduce(into: [.projects]) { areas, item in
            switch item {
            case .meeting: areas.formUnion([.meetings, .notes])
            case .note: areas.insert(.notes)
            case .conversation: areas.insert(.conversations)
            }
        }
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .projects) }
}

private extension ProjectItemID {
    var row: (table: String, id: UUID) {
        switch self {
        case .meeting(let id): ("meeting", id)
        case .note(let id): ("note", id)
        case .conversation(let id): ("conversation", id)
        }
    }
}

private extension String {
    var folded: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}

private extension Project {
    init(row: Row) throws {
        self.init(
            id: row["id"], name: row["name"], symbol: row["symbol"], colorHex: row["colorHex"], context: row["context"],
            connections: try (row["connections"] as String?).map { try JSONColumn.decode(from: $0) }, isArchived: row["isArchived"],
            createdAt: Date(stored: row["createdAt"]), updatedAt: Date(stored: row["updatedAt"])
        )
    }
}
