import Foundation
import GRDB
import NocthlyCore

/// "Erase data" in the privacy settings.
public struct DataEraser: DataErasing {
    private let database: NocthlyDatabase
    private let mirror: NotesMirror?
    private let connections: (any ConnectionManaging)?

    /// - Parameters:
    ///   - mirror: lets erased notes leave the mirror folder too.
    ///   - connections: disconnects and forgets the secrets of each connection when everything is erased.
    public init(database: NocthlyDatabase, mirror: NotesMirror? = nil, connections: (any ConnectionManaging)? = nil) {
        self.database = database
        self.mirror = mirror
        self.connections = connections
    }

    public func count() async throws -> StoredDataCount {
        try await database.read { db in
            func count(_ table: String) throws -> Int { try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table)") ?? 0 }
            return StoredDataCount(
                conversations: try count("conversation"), meetings: try count("meeting"), notes: try count("note"),
                captures: try count("capture"), connections: try count("connection")
            )
        }
    }

    public func erase(_ scope: DataScope) async throws {
        let isEverything = scope == .everything
        let erasesConversations = isEverything || scope == .conversations
        let erasesMeetings = isEverything || scope == .meetings
        let erasesNotes = isEverything || scope == .notes

        if isEverything, let connections {
            for state in await connections.currentStates() { try await connections.remove(id: state.id) }
        }
        try await database.write(Set(NocthlyDatabase.Area.allCases)) { db in
            if erasesConversations { try db.execute(sql: "DELETE FROM conversation") }
            if erasesMeetings {
                try db.execute(sql: "DELETE FROM meeting")
                try db.execute(sql: "UPDATE note SET meetingID = NULL WHERE meetingID IS NOT NULL")
                try db.execute(sql: "INSERT INTO segment_search(segment_search) VALUES ('rebuild')")
            }
            if erasesNotes {
                try db.execute(sql: "DELETE FROM note")
                try db.execute(sql: "INSERT INTO note_search(note_search) VALUES ('rebuild')")
            }
            if isEverything {
                try db.execute(sql: "DELETE FROM capture")
                try db.execute(sql: "DELETE FROM connection")
                if mirror == nil { try db.execute(sql: "DELETE FROM mirrored_note") }
            }
        }
        if erasesNotes, let mirror {
            // An unreachable folder is not a reason to fail: its files are removed when it comes back.
            _ = try? await mirror.sync()
            if isEverything { try await mirror.forgetPreviousFolders() }
        }
        await compact()

        // Last, because this is what can fail. Whatever stays is an orphan, removed on a later launch.
        if erasesMeetings { try FileManager.default.removeItemIfPresent(at: database.meetingsFolder) }
        if erasesNotes { try FileManager.default.removeItemIfPresent(at: NoteAttachments(database: database).folder) }
    }

    /// Rewrites the file so nothing erased can be recovered from its free space or its log.
    /// The records are gone either way, so a failure here (no disk space, for example) is not reported.
    private func compact() async {
        try? await database.writer.vacuum()
        try? await database.writer.barrierWriteWithoutTransaction { db in _ = try db.checkpoint(.truncate) }
    }
}
