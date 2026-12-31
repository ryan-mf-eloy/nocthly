import Foundation
import GRDB
import NocthlyCore

public struct ProjectStore: ProjectsRepository {
    /// For the values of an insert: the project, or none if it was deleted meanwhile. What is being saved matters more.
    static let existing = "(SELECT id FROM project WHERE id = ?)"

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
        try await database.write([.projects, .notes, .meetings, .conversations]) { db in
            // Without the project the assistant would reach everything, in a session that thinks it still cannot.
            try db.execute(sql: "UPDATE conversation SET backendSessionID = NULL WHERE projectID = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM project WHERE id = ?", arguments: [id])
        }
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

    public func assign(_ item: ProjectItemID, to projectID: UUID?) async throws {
        let (area, id, change): (NocthlyDatabase.Area, UUID, String) = switch item {
        case .meeting(let id): (.meetings, id, "UPDATE meeting SET projectID = \(Self.existing)")
        case .note(let id): (.notes, id, "UPDATE note SET projectID = \(Self.existing)")
        case .conversation(let id): (.conversations, id, "UPDATE conversation SET backendSessionID = NULL, projectID = \(Self.existing)")
        }
        let isMeeting = area == .meetings
        try await database.write(isMeeting ? [.meetings, .notes, .projects] : [area, .projects]) { db in
            if isMeeting {
                // Its note is about it, summary included. One that was put in another place stays there.
                try db.execute(sql: """
                    UPDATE note SET projectID = \(Self.existing)
                    WHERE meetingID = ? AND projectID IS (SELECT projectID FROM meeting WHERE id = note.meetingID)
                    """, arguments: [projectID, id])
            }
            try db.execute(sql: "\(change) WHERE id = ? AND projectID IS NOT ?", arguments: [projectID, id, projectID])
        }
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .projects) }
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
