import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

struct DatabaseTests {
    @Test func createsAPrivateFolderAndUsesWAL() async throws {
        let parent = try TemporaryFolder()
        let folder = parent.url.appending(path: "Nocthly")
        let database = try NocthlyDatabase(folder: folder)

        #expect(try permissions(of: folder) == 0o700)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "nocthly.sqlite").path))
        let (mode, foreignKeys) = try await database.read { db in
            (try String.fetchOne(db, sql: "PRAGMA journal_mode"), try Bool.fetchOne(db, sql: "PRAGMA foreign_keys"))
        }
        #expect(mode == "wal")
        #expect(foreignKeys == true)
    }

    @Test func tightensAnExistingFolder() throws {
        let folder = try TemporaryFolder()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.url.path)
        _ = try NocthlyDatabase(folder: folder.url)
        #expect(try permissions(of: folder.url) == 0o700)
    }

    @Test func keepsDataBetweenLaunches() async throws {
        let folder = try TemporaryFolder()
        let note = Note(body: "Plano", updatedAt: Date(timeIntervalSinceReferenceDate: 812_345_678.123_456_7))
        try await NoteStore(database: NocthlyDatabase(folder: folder.url)).save(note)
        #expect(try await NoteStore(database: NocthlyDatabase(folder: folder.url)).notes() == [note])
    }

    @Test func migratesOnceAndRefusesNewerFiles() async throws {
        let folder = try TemporaryFolder()
        let database = try NocthlyDatabase(folder: folder.url)
        let applied = try await database.read(Schema.migrator.appliedMigrations)
        #expect(applied == Schema.migrator.migrations)

        try await database.write([]) { try $0.execute(sql: "INSERT INTO grdb_migrations VALUES ('from the future')") }
        #expect(throws: StoreError.newerVersion) { try NocthlyDatabase(folder: folder.url) }
    }

    @Test func replacesADamagedFileAndKeepsIt() async throws {
        let folder = try TemporaryFolder()
        let garbage = String(repeating: "not a database ", count: 200)
        try folder.write(garbage, to: "nocthly.sqlite")
        #expect(throws: DatabaseError.self) { try NocthlyDatabase(folder: folder.url) }

        let (database, damaged) = try NocthlyDatabase.openReplacingDamaged(folder: folder.url)
        let file = try #require(damaged)
        #expect(try String(contentsOf: file, encoding: .utf8) == garbage)
        #expect(try await NoteStore(database: database).notes().isEmpty)
        #expect(try NocthlyDatabase.openReplacingDamaged(folder: folder.url).damagedFile == nil)
    }

    @Test func keepsTheFilesADamagedDatabaseMayStillNeed() async throws {
        let folder = try TemporaryFolder()
        try folder.write("img", to: "Attachments/a.png", age: 200_000)
        let shot = "Meetings/\(UUID().uuidString)/1.png"
        try folder.write("img", to: shot)
        try folder.write(String(repeating: "not a database ", count: 200), to: NocthlyDatabase.fileName)
        let (database, damaged) = try NocthlyDatabase.openReplacingDamaged(folder: folder.url)
        #expect(try await database.removeOrphanedFiles(olderThan: 0) == 0)
        #expect(folder.exists("Attachments/a.png") && folder.exists(shot))

        try FileManager.default.removeItem(at: #require(damaged))
        #expect(try await database.removeOrphanedFiles(olderThan: 0) == 2)
    }

    @Test func errorsAreInWordsForThePerson() async throws {
        let database = try NocthlyDatabase.inMemory()
        await #expect(throws: StoreError.database(code: 1)) {
            try await database.read { try $0.execute(sql: "SELECT segredo FROM nada") }
        }
        await #expect(throws: StoreError.diskFull) {
            try await database.write([]) { _ in throw DatabaseError(resultCode: .SQLITE_FULL, sql: "INSERT INTO note") }
        }
        for error in [StoreError.diskFull, .busy, .damaged, .inaccessible, .database(code: 1)] {
            #expect(!error.localizedDescription.contains("SQL"))
        }
    }

    @Test func savesEvenWhenTheCallerIsCancelled() async throws {
        let store = try NoteStore(database: .inMemory())
        let note = Note(body: "Último parágrafo")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await store.save(note)
        }
        try await task.value
        #expect(try await store.notes() == [note])
    }

    @Test func survivesConcurrentWritesAndReads() async throws {
        let folder = try TemporaryFolder()
        let database = try NocthlyDatabase(folder: folder.url)
        let notes = NoteStore(database: database), conversations = ConversationStore(database: database)
        let conversation = Conversation(title: "Carga")
        try await conversations.save(conversation)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<60 {
                group.addTask { try await notes.save(Note(body: "Nota número \(index)")) }
                group.addTask { try await conversations.save(.user("Mensagem \(index)"), in: conversation.id) }
                group.addTask { _ = try await notes.search("número", limit: 10) }
            }
            try await group.waitForAll()
        }
        #expect(try await notes.notes().count == 60)
        #expect(try await notes.search("número", limit: 100).count == 60)
        #expect(try await conversations.messages(in: conversation.id).count == 60)
        try await database.write([]) { db in
            try db.execute(sql: "INSERT INTO note_search(note_search, rank) VALUES ('integrity-check', 1)")
        }
    }

    @Test func removesFilesNothingRefersTo() async throws {
        let folder = try TemporaryFolder()
        let database = try NocthlyDatabase(folder: folder.url)
        let attachments = NoteAttachments(database: database), meetings = MeetingStore(database: database)
        let used = try attachments.save(ImageAttachment(data: pngBytes, mimeType: "image/png"))
        let unused = try attachments.save(ImageAttachment(data: pngBytes, mimeType: "image/jpeg"))
        try await NoteStore(database: database).save(Note(body: "![](\(used))"))
        let meeting = Meeting(title: "Real", appName: "Zoom")
        try await meetings.save(meeting)
        let kept = try meetings.folder(for: meeting.id), orphan = try meetings.folder(for: UUID())

        #expect(try await database.removeOrphanedFiles() == 0, "too recent to be sure")
        #expect(try await database.removeOrphanedFiles(olderThan: 0) == 2)
        #expect(folder.exists(used))
        #expect(!folder.exists(unused))
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
    }

    /// The version that people have applied 3, which now comes after 4.
    @Test func aFileOfTheReleasedVersionGetsWhatCameAfter() async throws {
        let folder = try TemporaryFolder(), id = UUID()
        do {
            let queue = try DatabaseQueue(path: folder.url.appending(path: NocthlyDatabase.fileName).path)
            try Schema.migrator.migrate(queue, upTo: "2")
            try await queue.write { db in
                try db.execute(sql: "INSERT INTO grdb_migrations VALUES ('3')")
                try db.execute(sql: """
                    INSERT INTO connection (id, name, catalogID, transport, auth, isEnabled, policies)
                    VALUES (?, 'Notion', 'notion', ?, ?, 1, '{}')
                    """, arguments: [
                        id, try JSONColumn.encode(ConnectionTransport.stdio(command: "x", arguments: [], environment: [:])), try JSONColumn.encode(ConnectionAuth.oauth),
                    ])
            }
            try queue.close()
        }
        let database = try NocthlyDatabase(folder: folder.url)
        #expect(Set(try await database.read(Schema.migrator.appliedMigrations)) == ["1", "2", "3", "4", "5", "6"])
        let connection = try #require(try await ConnectionStore(database: database).connections().first)
        #expect(connection.id == id && connection.account == nil && connection.toolKey == nil)
    }

    /// Two builds of version 4 went around, one without the last column.
    @Test(arguments: [false, true]) func aFileOfABuildInBetweenKeepsItsConversations(hasColumn: Bool) async throws {
        let folder = try TemporaryFolder(), id = UUID()
        do {
            let queue = try DatabaseQueue(path: folder.url.appending(path: NocthlyDatabase.fileName).path)
            try Schema.migrator.migrate(queue, upTo: "4")
            try await queue.write { db in
                if hasColumn { try db.execute(sql: "ALTER TABLE conversation ADD COLUMN hasNotes INTEGER NOT NULL DEFAULT 1") }
                try db.execute(sql: "INSERT INTO conversation (id, title, createdAt, updatedAt) VALUES (?, 'Antiga', 0, 0)", arguments: [id])
            }
            try queue.close()
        }
        let store = ConversationStore(database: try NocthlyDatabase(folder: folder.url))
        #expect(try await store.conversation(id: id)?.hasNotes == true)
        try await store.save(Conversation(title: "Nova"))
        #expect(try await store.conversations(in: nil, limit: 10).count == 2)
    }

    /// What people already have goes on in the version with projects and with what was copied.
    @Test func aFileOfTheVersionBeforeKeepsWhatItHad() async throws {
        let folder = try TemporaryFolder()
        let noteID = UUID(), conversationID = UUID(), meetingID = UUID(), segmentID = UUID(), captureID = UUID()
        do {
            let queue = try DatabaseQueue(path: folder.url.appending(path: NocthlyDatabase.fileName).path)
            try Schema.migrator.migrate(queue, upTo: "1")
            let question = try JSONColumn.encode([MessagePart.text("O que falta?")])
            try await queue.write { db in
                try db.execute(sql: """
                    INSERT INTO note (id, isPinned, createdAt, updatedAt, meetingID, body, title, text, links)
                    VALUES (?, 1, 10, 20, ?, '# Plano' || char(10) || 'Orçamento', 'Plano', 'Orçamento', '')
                    """, arguments: [noteID, meetingID])
                try db.execute(sql: """
                    INSERT INTO conversation (id, title, createdAt, updatedAt, model, backendSessionID)
                    VALUES (?, 'Pendências', 10, 20, NULL, 'sessao')
                    """, arguments: [conversationID])
                try db.execute(sql: """
                    INSERT INTO message (conversationID, id, role, createdAt, model, parts) VALUES (?, ?, 'user', 10, NULL, ?)
                    """, arguments: [conversationID, UUID(), question])
                try db.execute(sql: """
                    INSERT INTO meeting (id, title, appName, startedAt, endedAt, attendees, calendarEventID, summary)
                    VALUES (?, 'Trimestre', 'Zoom', 10, 70, '["Marina"]', 'evento', 'Tudo certo')
                    """, arguments: [meetingID])
                try db.execute(sql: """
                    INSERT INTO segment (meetingID, id, source, speaker, start, end, text)
                    VALUES (?, ?, 'others', 'Marina', 1, 2, 'O orçamento passou')
                    """, arguments: [meetingID, segmentID])
                try db.execute(sql: """
                    INSERT INTO insight (meetingID, id, kind, text, detail, owner, time, sources, isDone)
                    VALUES (?, ?, 'actionItem', 'Gravar o vídeo', NULL, NULL, 2, '[]', 0)
                    """, arguments: [meetingID, UUID()])
                try db.execute(sql: """
                    INSERT INTO capture (id, kind, path, createdAt, pixelWidth, pixelHeight, duration, recognizedText)
                    VALUES (?, 'screenshot', '/tmp/a.png', 10, 4, 3, NULL, 'Fatura')
                    """, arguments: [captureID])
            }
            try queue.close()
        }

        let database = try NocthlyDatabase(folder: folder.url)
        let notes = NoteStore(database: database), conversations = ConversationStore(database: database)
        let meetings = MeetingStore(database: database), projects = ProjectStore(database: database)

        let note = try #require(try await notes.note(id: noteID))
        #expect(note.body == "# Plano\nOrçamento" && note.isPinned && note.meetingID == meetingID && note.projectID == nil)
        #expect(try await notes.search("orcamento", limit: 5).map(\.note.id) == [noteID])
        let conversation = try #require(try await conversations.conversation(id: conversationID))
        #expect(conversation.title == "Pendências" && conversation.backendSessionID == "sessao" && conversation.projectID == nil)
        #expect(try await conversations.messages(in: conversationID).map(\.parts) == [[.text("O que falta?")]])
        let record = try #require(try await meetings.record(id: meetingID))
        #expect(record.meeting.summary == "Tudo certo" && record.meeting.attendees == ["Marina"] && record.meeting.projectID == nil)
        // Of the event only its id was kept: when it was is when the meeting was.
        #expect(record.meeting.event?.id == "evento" && record.meeting.event?.start == record.meeting.startedAt && record.meeting.language == nil)
        #expect(note.event == nil)
        #expect(record.segments.map(\.id) == [segmentID] && record.insights.map(\.text) == ["Gravar o vídeo"])
        #expect(try await meetings.search("orcamento", in: nil, limit: 5).map(\.segment.id) == [segmentID])
        #expect(try await meetings.digests(of: [meetingID])[meetingID]?.openTasks == 1)
        #expect(try await CaptureStore(database: database).captures(limit: 5).map(\.id) == [captureID])

        // And it all takes part in what is new.
        let project = Project(name: "Lançamento")
        try await projects.save(project)
        for item in [ProjectItemID.note(noteID), .meeting(meetingID), .conversation(conversationID)] {
            try await projects.assign(item, to: project.id)
        }
        #expect(try await projects.items(in: project.id, limit: 10).count == 3)
        #expect(try await notes.note(id: noteID)?.body == note.body)
    }
}
