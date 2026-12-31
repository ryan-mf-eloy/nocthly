import Foundation
import GRDB
import NocthlyCore

public struct MeetingStore: MeetingsRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    /// Most recent first.
    public func meetings(in projectID: UUID?, limit: Int) async throws -> [Meeting] {
        try await database.read { db in
            try Row.fetchAll(
                db, sql: """
                    SELECT * FROM meeting WHERE \(projectID == nil ? "?1 IS NULL" : "projectID = ?1")
                    ORDER BY startedAt DESC, pk DESC LIMIT ?2
                    """, arguments: [projectID, max(limit, 0)]
            ).map(Meeting.init(row:))
        }
    }

    /// An id is the one of the series, an "@" and what tells the occurrence. "A" is what comes after "@".
    public func meetings(inSeries series: String, limit: Int) async throws -> [Meeting] {
        try await database.read { db in
            try Row.fetchAll(
                db, sql: """
                    SELECT * FROM meeting
                    WHERE calendarEventID = ?1 OR (calendarEventID >= ?1 || '@' AND calendarEventID < ?1 || 'A')
                    ORDER BY startedAt DESC, pk DESC LIMIT ?2
                    """, arguments: [series, max(limit, 0)]
            ).map(Meeting.init(row:)).filter { $0.event?.series == series }
        }
    }

    public func digests(of ids: [UUID]) async throws -> [UUID: MeetingDigest] {
        guard !ids.isEmpty else { return [:] }
        return try await database.read { db in
            var digests: [UUID: MeetingDigest] = [:], uninvited: [UUID] = []
            let rows = try Row.fetchCursor(db, sql: Self.digests(count: ids.count), arguments: StatementArguments(ids))
            while let row = try rows.next() {
                let id: UUID = row["id"], digest = MeetingDigest(
                    openTasks: row["openTasks"], decisions: row["decisions"], people: try JSONColumn.decode(from: row["attendees"])
                )
                digests[id] = digest
                if digest.people.isEmpty { uninvited.append(id) }
            }
            guard !uninvited.isEmpty else { return digests }
            let voices = try Row.fetchAll(db, sql: Self.voices(count: uninvited.count), arguments: StatementArguments(uninvited))
            for (id, voices) in Dictionary(grouping: voices, by: { $0["meetingID"] as UUID }) {
                digests[id]?.people = MeetingDigest.people(heard: voices.map { $0["speaker"] })
            }
            return digests
        }
    }

    // Both only read indexes made for them, besides the line of the meeting itself.
    static func digests(count: Int) -> String {
        func open(_ kind: MeetingInsight.Kind) -> String {
            "(SELECT count(*) FROM insight WHERE meetingID = meeting.id AND kind = '\(kind.rawValue)' AND isDone = 0)"
        }
        return """
            SELECT id, attendees, \(open(.actionItem)) AS openTasks, \(open(.decision)) AS decisions
            FROM meeting WHERE id IN (\(databaseQuestionMarks(count: count)))
            """
    }

    static func voices(count: Int) -> String {
        """
        SELECT meetingID, speaker FROM segment
        WHERE meetingID IN (\(databaseQuestionMarks(count: count))) AND source = '\(AudioSource.others.rawValue)' AND speaker IS NOT NULL
        GROUP BY meetingID, speaker ORDER BY min(start), min(pk)
        """
    }

    /// Segments, insights and shots come in the order they happened.
    public func record(id: UUID) async throws -> MeetingRecord? {
        try await database.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM meeting WHERE id = ?", arguments: [id]) else { return nil }
            func children(of table: String, by time: String) throws -> [Row] {
                try Row.fetchAll(db, sql: "SELECT * FROM \(table) WHERE meetingID = ? ORDER BY \(time), pk", arguments: [id])
            }
            return MeetingRecord(
                meeting: try Meeting(row: row),
                segments: try children(of: "segment", by: "start").map(TranscriptSegment.init(row:)),
                insights: try children(of: "insight", by: "time").map(MeetingInsight.init(row:)),
                shots: try children(of: "shot", by: "time").map(MeetingShot.init(row:))
            )
        }
    }

    public func save(_ meeting: Meeting) async throws {
        try await database.write([.meetings]) { db in
            try db.execute(sql: """
                INSERT INTO meeting (id, title, appName, startedAt, endedAt, attendees, calendarEventID, event, language, summary, projectID)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, \(ProjectStore.existing))
                ON CONFLICT (id) DO UPDATE SET
                    title = excluded.title, appName = excluded.appName, startedAt = excluded.startedAt,
                    endedAt = excluded.endedAt, attendees = excluded.attendees,
                    language = excluded.language, summary = excluded.summary
                """, arguments: [
                    meeting.id, meeting.title, meeting.appName, meeting.startedAt.stored, meeting.endedAt?.stored,
                    try JSONColumn.encode(meeting.attendees), meeting.event?.id, try meeting.event.map(JSONColumn.encode), meeting.language,
                    meeting.summary, meeting.projectID,
                ])
        }
    }

    public func link(_ id: UUID, to event: CalendarEvent?) async throws {
        try await database.write([.meetings]) { db in
            guard var meeting = try Row.fetchOne(db, sql: "SELECT * FROM meeting WHERE id = ?", arguments: [id]).map(Meeting.init(row:)) else { return }
            meeting.link(to: event)
            try db.execute(
                sql: "UPDATE meeting SET title = ?, attendees = ?, calendarEventID = ?, event = ? WHERE id = ?",
                arguments: [meeting.title, try JSONColumn.encode(meeting.attendees), meeting.event?.id, try meeting.event.map(JSONColumn.encode), id]
            )
        }
    }

    /// A segment that was already saved is replaced.
    /// - Throws: `StoreError.meetingNotFound` when it was never saved or was deleted meanwhile, like the other methods that add to a meeting.
    public func append(_ segments: [TranscriptSegment], to meetingID: UUID) async throws {
        guard !segments.isEmpty else { return }
        try await database.write([.meetings]) { db in
            try db.requiring(.meetingNotFound) {
                for segment in segments { try segment.save(to: db, meetingID: meetingID) }
            }
        }
    }

    public func save(_ insight: MeetingInsight, in meetingID: UUID) async throws {
        try await database.write([.meetings]) { db in
            try db.requiring(.meetingNotFound) {
                try db.execute(sql: """
                    INSERT INTO insight (meetingID, id, kind, text, detail, owner, time, sources, isDone)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT (meetingID, id) DO UPDATE SET
                        kind = excluded.kind, text = excluded.text, detail = excluded.detail, owner = excluded.owner,
                        time = excluded.time, sources = excluded.sources, isDone = excluded.isDone
                    """, arguments: [
                        meetingID, insight.id, insight.kind.rawValue, insight.text, insight.detail, insight.owner,
                        insight.time, try JSONColumn.encode(insight.sources), insight.isDone,
                    ])
            }
        }
    }

    public func save(_ shot: MeetingShot, in meetingID: UUID) async throws {
        try await database.write([.meetings]) { db in
            try db.requiring(.meetingNotFound) {
                try db.execute(sql: """
                    INSERT INTO shot (meetingID, id, fileName, time, recognizedText) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (meetingID, id) DO UPDATE SET
                        fileName = excluded.fileName, time = excluded.time, recognizedText = excluded.recognizedText
                    """, arguments: [meetingID, shot.id, shot.fileName, shot.time, shot.recognizedText])
            }
        }
    }

    public func deleteInsight(id: UUID, from meetingID: UUID) async throws {
        try await database.write([.meetings]) { db in
            try db.execute(sql: "DELETE FROM insight WHERE meetingID = ? AND id = ?", arguments: [meetingID, id])
        }
    }

    /// The files go first: if they cannot be removed, the meeting stays listed and can be deleted again.
    public func delete(id: UUID) async throws {
        try FileManager.default.removeItemIfPresent(at: path(for: id))
        try await database.write([.meetings, .notes]) { db in
            try Self.remove(id, from: db)
        }
        await database.forgetWords(in: "segment_search")
    }

    /// Its note stays, and keeps the event that it was with through it.
    private static func remove(_ id: UUID, from db: Database) throws {
        try db.execute(sql: """
            UPDATE note SET meetingID = NULL, event = coalesce(event, (SELECT event FROM meeting WHERE id = ?1)) WHERE meetingID = ?1
            """, arguments: [id])
        try db.execute(sql: "DELETE FROM meeting WHERE id = ?", arguments: [id])
    }

    /// Deletes the finished meetings that ended before `date`, as if the person had deleted each one.
    /// - Returns: how many.
    @discardableResult
    func removeExpired(endedBefore date: Date, besides kept: Set<UUID> = []) async throws -> Int {
        let old = try await database.read { try UUID.fetchAll($0, sql: "SELECT id FROM meeting WHERE endedAt < ?", arguments: [date.stored]) }
            .filter { !kept.contains($0) }
        guard !old.isEmpty else { return 0 }
        for id in old { try FileManager.default.removeItemIfPresent(at: path(for: id)) }
        try await database.write([.meetings, .notes]) { db in
            for id in old { try Self.remove(id, from: db) }
        }
        await database.forgetWords(in: "segment_search")
        return old.count
    }

    public func deleteShot(id: UUID, from meetingID: UUID) async throws {
        let name = try await database.read { db in
            try String.fetchOne(db, sql: "SELECT fileName FROM shot WHERE meetingID = ? AND id = ?", arguments: [meetingID, id])
        }
        guard let name else { return }
        try FileManager.default.removeItemIfPresent(at: path(for: meetingID).appending(path: name))
        try await database.write([.meetings]) { db in
            try db.execute(sql: "DELETE FROM shot WHERE meetingID = ? AND id = ?", arguments: [meetingID, id])
        }
    }

    /// Finds transcript segments that have every word of `query`, ignoring accents and case. Words may be incomplete.
    /// Equally good matches come from the most recent meeting first.
    public func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [(meeting: Meeting, segment: TranscriptSegment)] {
        let query = SearchQuery(query)
        guard !query.isEmpty, limit > 0 else { return [] }
        return try await database.read { db in
            let symbols = query.symbolConditions(on: "segment.text")
            let rows = if let pattern = query.pattern {
                try Row.fetchAll(db, sql: """
                    WITH hit AS MATERIALIZED (
                        SELECT rowid AS pk, bm25(segment_search) AS score FROM segment_search WHERE segment_search MATCH ?
                    )
                    SELECT segment.* FROM hit
                    JOIN segment ON segment.pk = hit.pk JOIN meeting ON meeting.id = segment.meetingID
                    WHERE (?2 IS NULL OR meeting.projectID = ?2)\(symbols)
                    ORDER BY round(hit.score, 2), meeting.startedAt DESC, segment.start LIMIT ?
                    """, arguments: [pattern, projectID] + StatementArguments(query.symbols) + [limit])
            } else {
                try Row.fetchAll(db, sql: """
                    SELECT segment.* FROM segment JOIN meeting ON meeting.id = segment.meetingID
                    WHERE (?1 IS NULL OR meeting.projectID = ?1)\(symbols) ORDER BY meeting.startedAt DESC, segment.start LIMIT ?
                    """, arguments: [projectID] + StatementArguments(query.symbols) + [limit])
            }
            var meetings: [UUID: Meeting] = [:]
            return try rows.compactMap { row in
                let id: UUID = row["meetingID"]
                if meetings[id] == nil {
                    meetings[id] = try Row.fetchOne(db, sql: "SELECT * FROM meeting WHERE id = ?", arguments: [id]).map(Meeting.init(row:))
                }
                return try meetings[id].map { (meeting: $0, segment: try TranscriptSegment(row: row)) }
            }
        }
    }

    /// Creates the folder when needed.
    public func folder(for meetingID: UUID) throws -> URL {
        let folder = path(for: meetingID)
        try NocthlyDatabase.makePrivateFolder(database.folder)
        try NocthlyDatabase.makePrivateFolder(folder)
        return folder
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .meetings) }

    private func path(for id: UUID) -> URL { database.meetingsFolder.appending(path: id.uuidString) }

    /// An image saved while its meeting was being deleted leaves a folder nobody can see.
    func removeOrphanedFolders(olderThan age: TimeInterval) async throws -> Int {
        let folders = FileManager.default.items(in: database.meetingsFolder, olderThan: age)
        guard !folders.isEmpty, database.damagedFiles.isEmpty else { return 0 }
        let known = try await database.read { try Set(UUID.fetchAll($0, sql: "SELECT id FROM meeting")) }
        let orphans = folders.filter { folder in UUID(uuidString: folder.lastPathComponent).map { !known.contains($0) } ?? false }
        for folder in orphans { try FileManager.default.removeItemIfPresent(at: folder) }
        return orphans.count
    }
}

private extension Meeting {
    init(row: Row) throws {
        let start = Date(stored: row["startedAt"]), end = (row["endedAt"] as Double?).map(Date.init(stored:))
        // Before version 6 only the id was kept.
        let event = try (row["event"] as String?).map { try JSONColumn.decode(LinkedEvent.self, from: $0) }
            ?? (row["calendarEventID"] as String?).map { LinkedEvent(id: $0, start: start, end: end ?? start) }
        self.init(
            id: row["id"], title: row["title"], appName: row["appName"], startedAt: start, endedAt: end,
            attendees: try JSONColumn.decode(from: row["attendees"]), event: event, language: row["language"], summary: row["summary"],
            projectID: row["projectID"]
        )
    }
}

private extension TranscriptSegment {
    init(row: Row) throws {
        self.init(
            id: row["id"], source: try .init(stored: row["source"]), speaker: row["speaker"],
            text: row["text"], start: row["start"], end: row["end"]
        )
    }

    func save(to db: Database, meetingID: UUID) throws {
        try db.cachedStatement(sql: """
            INSERT INTO segment (meetingID, id, source, speaker, start, end, text) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (meetingID, id) DO UPDATE SET
                source = excluded.source, speaker = excluded.speaker, start = excluded.start, end = excluded.end, text = excluded.text
            """).execute(arguments: [meetingID, id, source.rawValue, speaker, start, end, text])
    }
}

private extension MeetingInsight {
    init(row: Row) throws {
        self.init(
            id: row["id"], kind: try .init(stored: row["kind"]), text: row["text"], detail: row["detail"], owner: row["owner"],
            time: row["time"], sources: try JSONColumn.decode(from: row["sources"]), isDone: row["isDone"]
        )
    }
}

private extension MeetingShot {
    init(row: Row) {
        self.init(id: row["id"], fileName: row["fileName"], time: row["time"], recognizedText: row["recognizedText"])
    }
}
