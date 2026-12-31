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

    /// What people already have goes on in the version with projects and with what was copied.
    @Test func anOlderFileKeepsWhatItHad() throws {
        let queue = try DatabaseQueue()
        try Schema.migrator.migrate(queue, upTo: "1")
        let id = UUID()
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO meeting (id, title, appName, startedAt, attendees, summary) VALUES (?, 'Antiga', '', 0, '[]', '')", arguments: [id]
            )
        }
        try Schema.migrator.migrate(queue)
        let row = try queue.read { try Row.fetchOne($0, sql: "SELECT id, title, projectID FROM meeting") }
        #expect(row?["title"] == "Antiga")
        #expect(row?["projectID"] == UUID?.none)
    }
}
