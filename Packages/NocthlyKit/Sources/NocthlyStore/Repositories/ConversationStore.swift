import Foundation
import GRDB
import NocthlyCore

public struct ConversationStore: ConversationsRepository {
    private let database: NocthlyDatabase
    private let undoTime: Duration

    /// - Parameter undoTime: how long the files of a deleted conversation wait for it to be brought back.
    public init(database: NocthlyDatabase, undoTime: Duration = .seconds(60)) {
        self.database = database
        self.undoTime = undoTime
    }

    /// Most recently active first.
    public func conversations(in projectID: UUID?, limit: Int) async throws -> [Conversation] {
        try await database.read { db in
            try Row.fetchAll(
                db, sql: """
                    SELECT * FROM conversation WHERE \(projectID == nil ? "?1 IS NULL" : "projectID = ?1")
                    ORDER BY updatedAt DESC, pk DESC LIMIT ?2
                    """, arguments: [projectID, max(limit, 0)]
            ).map(Conversation.init(row:))
        }
    }

    public func conversation(id: UUID) async throws -> Conversation? {
        try await database.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM conversation WHERE id = ?", arguments: [id]).map(Conversation.init(row:))
        }
    }

    public func save(_ conversation: Conversation) async throws {
        try await database.write([.conversations]) { db in
            try db.execute(sql: """
                INSERT INTO conversation (id, title, createdAt, updatedAt, model, backendSessionID, projectID, hasNotes)
                VALUES (?, ?, ?, ?, ?, ?, \(ProjectStore.existing), ?)
                ON CONFLICT (id) DO UPDATE SET
                    title = excluded.title, createdAt = excluded.createdAt, updatedAt = excluded.updatedAt,
                    model = excluded.model, hasNotes = conversation.hasNotes OR excluded.hasNotes,
                    -- An answer that ends after the conversation moved must not bring back the session of the other project.
                    backendSessionID = CASE WHEN conversation.projectID IS excluded.projectID THEN excluded.backendSessionID END
                """, arguments: [
                    conversation.id, conversation.title, conversation.createdAt.stored, conversation.updatedAt.stored,
                    try conversation.model.map(JSONColumn.encode), conversation.backendSessionID, conversation.projectID, conversation.hasNotes,
                ])
        }
    }

    /// Deletes the conversation and its messages. Its files go a little later, or with the orphans of a later launch if the app quits first.
    public func delete(id: UUID) async throws {
        let files = try await database.write([.conversations]) { db in
            let files = try AttachmentStore.files(of: id, db)
            try db.execute(sql: "DELETE FROM conversation WHERE id = ?", arguments: [id])
            return files
        }
        await database.emptyLog()
        guard !files.isEmpty else { return }
        Task(priority: .background) { [database, undoTime] in
            try await Task.sleep(for: undoTime)
            // Brought back meanwhile, its messages mention them again.
            try await AttachmentStore(database: database).removeOrphans(among: files, olderThan: 0)
        }
    }

    public func messages(in conversationID: UUID) async throws -> [ChatMessage] {
        try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM message WHERE conversationID = ? ORDER BY pk", arguments: [conversationID])
                .map(ChatMessage.init(row:))
        }
    }

    /// Also moves the conversation up to the message's date.
    /// - Throws: `StoreError.conversationNotFound` when it was never saved or was deleted meanwhile.
    public func save(_ message: ChatMessage, in conversationID: UUID) async throws {
        try await database.write([.conversations]) { db in
            try db.requiring(.conversationNotFound) {
                try db.execute(sql: """
                    INSERT INTO message (conversationID, id, role, createdAt, model, parts) VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT (conversationID, id) DO UPDATE SET
                        role = excluded.role, createdAt = excluded.createdAt, model = excluded.model, parts = excluded.parts
                    """, arguments: [
                        conversationID, message.id, message.role.rawValue, message.createdAt.stored,
                        try message.model.map(JSONColumn.encode), try JSONColumn.encode(message.parts),
                    ])
            }
            try db.execute(
                sql: "UPDATE conversation SET updatedAt = ?1 WHERE id = ?2 AND updatedAt < ?1",
                arguments: [message.createdAt.stored, conversationID]
            )
        }
    }

    public func rewind(_ conversationID: UUID, before messageID: UUID) async throws {
        try await database.write([.conversations]) { db in
            try db.execute(
                sql: """
                    DELETE FROM message WHERE conversationID = ?1
                        AND pk >= (SELECT pk FROM message WHERE conversationID = ?1 AND id = ?2)
                    """, arguments: [conversationID, messageID]
            )
            guard db.changesCount > 0 else { return }
            try db.execute(sql: "UPDATE conversation SET backendSessionID = NULL WHERE id = ?", arguments: [conversationID])
        }
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .conversations) }
}

extension ConversationStore: WidgetDeedsRepository {
    /// One that a newer version kept in a way this one cannot read is left out.
    public func deeds(in conversationID: UUID) async throws -> [WidgetDeed] {
        try await database.read { db in
            try String.fetchAll(db, sql: "SELECT deed FROM deed WHERE conversationID = ? ORDER BY pk", arguments: [conversationID])
                .compactMap { try? JSONColumn.decode(from: $0) }
        }
    }

    /// No list of conversations changes with it.
    public func save(_ deed: WidgetDeed, in conversationID: UUID) async throws {
        try await database.write([]) { db in
            try db.requiring(.conversationNotFound) {
                try db.execute(sql: "INSERT INTO deed (conversationID, deed) VALUES (?, ?)", arguments: [conversationID, try JSONColumn.encode(deed)])
            }
        }
    }
}

extension Database {
    /// Runs a statement whose only foreign key is its parent, and names the missing parent when it fails.
    func requiring(_ missingParent: StoreError, _ body: () throws -> Void) throws {
        do {
            try body()
        } catch let error as DatabaseError where error.extendedResultCode == .SQLITE_CONSTRAINT_FOREIGNKEY {
            throw missingParent
        }
    }
}

private extension Conversation {
    init(row: Row) throws {
        self.init(
            id: row["id"], title: row["title"],
            createdAt: Date(stored: row["createdAt"]), updatedAt: Date(stored: row["updatedAt"]),
            model: try (row["model"] as String?).map { try JSONColumn.decode(from: $0) },
            backendSessionID: row["backendSessionID"], projectID: row["projectID"], hasNotes: row["hasNotes"]
        )
    }
}

private extension ChatMessage {
    init(row: Row) throws {
        self.init(
            id: row["id"], role: try .init(stored: row["role"]), parts: try JSONColumn.decode(from: row["parts"]),
            createdAt: Date(stored: row["createdAt"]),
            model: try (row["model"] as String?).map { try JSONColumn.decode(from: $0) }
        )
    }
}

extension RawRepresentable where RawValue == String {
    init(stored value: String) throws {
        guard let known = Self(rawValue: value) else {
            throw DatabaseError(message: "unknown \(Self.self): \(value)")
        }
        self = known
    }
}
