import Foundation
import GRDB
import NocthlyCore

/// "Erase data" in the privacy settings.
public struct DataEraser: DataErasing {
    private let database: NocthlyDatabase
    private let mirror: NotesMirror?
    private let exporter: MeetingExporter?
    private let connections: (any ConnectionManaging)?
    private let calendars: (any CalendarConnecting)?
    private let skills: URL?
    private let forgetRecordings: @Sendable () throws -> Void

    /// - Parameters:
    ///   - mirror: lets erased notes leave the mirror folder too.
    ///   - exporter: forgets which meetings it wrote to the person's folder. The files there are theirs and stay.
    ///   - connections: disconnects and forgets the secrets of each connection when everything is erased.
    ///   - calendars: the same for the calendars that are not connections.
    ///   - skills: the folder with those the person wrote or added. The ones of other programs stay.
    ///   - forgetRecordings: removes what a crash left of recordings that never became a file of the person.
    public init(
        database: NocthlyDatabase, mirror: NotesMirror? = nil, exporter: MeetingExporter? = nil,
        connections: (any ConnectionManaging)? = nil, calendars: (any CalendarConnecting)? = nil, skills: URL? = nil,
        forgetRecordings: @escaping @Sendable () throws -> Void = {}
    ) {
        self.database = database
        self.mirror = mirror
        self.exporter = exporter
        self.connections = connections
        self.calendars = calendars
        self.skills = skills
        self.forgetRecordings = forgetRecordings
    }

    public func count() async throws -> StoredDataCount {
        let skills = skills.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path).filter { !$0.hasPrefix(".") }.count } ?? 0
        return try await database.read { db in
            func count(_ table: String) throws -> Int { try Int.fetchOne(db, sql: "SELECT count(*) FROM \(table)") ?? 0 }
            return StoredDataCount(
                conversations: try count("conversation"), meetings: try count("meeting"), notes: try count("note"),
                captures: try count("capture"), connections: try count("connection") + count("calendar_account"), clips: try count("clip"),
                projects: try count("project"), terms: try count("term"), memories: try count("memory"), knowledge: try count("knowledge"), skills: skills
            )
        }
    }

    public func erase(_ scope: DataScope) async throws {
        let isEverything = scope == .everything
        let erasesConversations = isEverything || scope == .conversations
        let erasesMeetings = isEverything || scope == .meetings
        let erasesNotes = isEverything || scope == .notes
        let erasesClips = isEverything || scope == .clips
        let erasesPersonal = isEverything || scope == .personal

        // One thing that cannot be removed, e.g. a secret in a locked keychain, does not keep the rest.
        var failure: (any Error)?
        if isEverything, let connections {
            for state in await connections.currentStates() {
                do { try await connections.remove(id: state.id) } catch { failure = error }
            }
        }
        if isEverything, let calendars {
            do { try await calendars.removeAll() } catch { failure = error }
        }
        // A file edited since the last sync would bring its note back.
        if erasesNotes, let mirror { _ = try? await mirror.sync() }
        // One that resisted stays in the list, or nobody could try again.
        let forgetsConnections = isEverything && failure == nil
        try await database.write(Set(NocthlyDatabase.Area.allCases)) { db in
            if erasesConversations { try db.execute(sql: "DELETE FROM conversation") }
            if erasesMeetings {
                try db.execute(sql: "DELETE FROM meeting")
                try db.execute(sql: "UPDATE note SET meetingID = NULL WHERE meetingID IS NOT NULL")
                try NocthlyDatabase.forgetWords(in: "segment_search", db)
            }
            if erasesNotes {
                try db.execute(sql: "DELETE FROM note")
                try NocthlyDatabase.forgetWords(in: "note_search", db)
            }
            if erasesClips {
                try db.execute(sql: "DELETE FROM clip")
                try NocthlyDatabase.forgetWords(in: "clip_search", db)
            }
            if erasesPersonal {
                for table in ["term", "memory", "knowledge"] { try db.execute(sql: "DELETE FROM \(table)") }
                try NocthlyDatabase.forgetWords(in: "passage_search", db)
            }
            if isEverything {
                try db.execute(sql: "DELETE FROM project")
                try db.execute(sql: "DELETE FROM capture")
                if forgetsConnections {
                    try db.execute(sql: "DELETE FROM connection")
                    // The conversations that could name one are gone as well.
                    try db.execute(sql: "DELETE FROM used_tool_key")
                    try db.execute(sql: "DELETE FROM calendar_account")
                }
                if mirror == nil { try db.execute(sql: "DELETE FROM mirrored_note") }
            }
        }
        if erasesNotes, let mirror {
            // An unreachable folder is not a reason to fail: its files are removed when it comes back.
            _ = try? await mirror.sync()
            if isEverything {
                do { try await mirror.forgetPreviousFolders() } catch { failure = error }
            }
        }
        if erasesMeetings, let exporter {
            do { try await exporter.prune() } catch { failure = error }
        }
        await compact()

        // A file of these that stays is an orphan, removed on a later launch.
        var files: [URL] = []
        if erasesMeetings { files.append(database.meetingsFolder) }
        if erasesPersonal, let skills { files.append(skills) }
        if erasesNotes { files.append(NoteAttachments(database: database).folder) }
        if erasesConversations { files.append(database.filesFolder) }
        // A database put aside because it was damaged still has most of its text.
        if isEverything { files += database.damagedFiles }
        for file in files {
            do { try FileManager.default.removeItemIfPresent(at: file) } catch { failure = error }
        }
        // A question that was being written may still count on one of them.
        if erasesConversations { database.announce(.conversations) }
        // Something may have been copied since, and its file is not one of these.
        if erasesClips {
            do { try await ClipStore(database: database).removeLeftovers() } catch { failure = error }
        }
        if isEverything {
            do { try forgetRecordings() } catch { failure = error }
        }
        if let failure { throw failure }
    }

    /// Rewrites the file so nothing erased can be recovered from its free space or its log.
    /// The records are gone either way, so a failure here (no disk space, for example) is not reported.
    private func compact() async {
        try? await database.writer.vacuum()
        await database.emptyLog()
    }
}
