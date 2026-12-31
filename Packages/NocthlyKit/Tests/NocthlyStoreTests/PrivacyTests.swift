import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

/// What the person deletes is gone, what they keep can be taken away, and what they never asked for is not written.
struct PrivacyTests {
    let app: TemporaryFolder
    let database: NocthlyDatabase

    init() throws {
        app = try TemporaryFolder()
        database = try NocthlyDatabase(folder: app.url)
    }

    private func stored(in folder: URL? = nil) throws -> Data {
        try ["", "-wal"].reduce(into: Data()) { all, end in
            let file = (folder ?? app.url).appending(path: NocthlyDatabase.fileName + end)
            if FileManager.default.fileExists(atPath: file.path) { all.append(try Data(contentsOf: file)) }
        }
    }

    // MARK: Deleted words

    @Test func theWordsOfWhatWasDeletedAreNotInTheFile() async throws {
        let notes = NoteStore(database: database), meetings = MeetingStore(database: database), conversations = ConversationStore(database: database)
        try await notes.save(Note(body: "Fica guardada"))
        let note = Note(body: "# Zirconia\nhexafluor"), meeting = Meeting(title: "Wolframite", appName: "Zoom"), talk = Conversation(title: "Quetzalcoatl")
        try await notes.save(note)
        try await meetings.save(meeting)
        try await meetings.append([TranscriptSegment(source: .me, text: "molybdenum", start: 0, end: 1)], to: meeting.id)
        try await conversations.save(talk)
        // The index leaves out what two words have in common, so an end is looked for too.
        let words = ["irconia", "exafluor", "olframite", "olybdenum", "uetzalcoatl"]
        for word in words { #expect(try stored().range(of: Data(word.utf8)) != nil, "\(word)") }

        try await notes.delete(id: note.id)
        try await meetings.delete(id: meeting.id)
        try await conversations.delete(id: talk.id)
        for word in words { #expect(try stored().range(of: Data(word.utf8)) == nil, "\(word)") }
        #expect(try await notes.search("guardada", in: nil, limit: 5).count == 1)
    }

    /// A database from before had them in the index, and nothing deleted there would have taken them away.
    @Test func theOnesOfBeforeLeaveWithTheMigration() async throws {
        let folder = try TemporaryFolder(), id = UUID()
        do {
            let old = try DatabaseQueue(path: folder.url.appending(path: NocthlyDatabase.fileName).path)
            try Schema.migrator.migrate(old, upTo: "2")
            try await old.write { db in
                for (id, text) in [(id, "hexafluor"), (UUID(), "guardada")] {
                    try db.execute(sql: """
                        INSERT INTO note (id, isPinned, createdAt, updatedAt, body, title, text, links) VALUES (?, 0, 0, 0, '', '', ?, '')
                        """, arguments: [id, text])
                }
            }
            try await old.write { try $0.execute(sql: "PRAGMA secure_delete = ON; DELETE FROM note WHERE text = 'hexafluor'") }
            try old.close()
        }
        #expect(try stored(in: folder.url).range(of: Data("exafluor".utf8)) != nil)
        let new = try NocthlyDatabase(folder: folder.url)
        await new.emptyLog()
        #expect(try stored(in: folder.url).range(of: Data("exafluor".utf8)) == nil)
        #expect(try await NoteStore(database: new).search("guardada", in: nil, limit: 5).count == 1)
    }

    /// The migration only cleans, so one that cannot end keeps nobody out and puts nothing aside.
    @Test func aCleaningThatFailsDoesNotCloseTheDatabase() async throws {
        let folder = try TemporaryFolder()
        do {
            let old = try DatabaseQueue(path: folder.url.appending(path: NocthlyDatabase.fileName).path)
            try Schema.migrator.migrate(old, upTo: "2")
            try await old.write { db in
                try db.execute(sql: """
                    INSERT INTO note (id, isPinned, createdAt, updatedAt, body, title, text, links) VALUES (?, 0, 0, 0, 'guardada', '', 'guardada', '');
                    DROP TABLE segment_search
                    """, arguments: [UUID()])
            }
            try old.close()
        }
        let opened = try NocthlyDatabase.openReplacingDamaged(folder: folder.url)
        #expect(opened.damagedFile == nil)
        #expect(try await NoteStore(database: opened.database).search("guardada", in: nil, limit: 5).count == 1)
        // It is still to be done.
        #expect(try await opened.database.read(Schema.migrator.appliedMigrations) == ["1", "2", "4", "5", "6"])
    }

    // MARK: A Mac that goes off

    /// The two files as they are while the meeting runs are what a crash leaves.
    @Test func aMeetingCutShortHasAllThatWasWritten() async throws {
        let meetings = MeetingStore(database: database), meeting = Meeting(title: "Kickoff", appName: "Zoom")
        try await meetings.save(meeting)
        for number in 0..<20 {
            try await meetings.append([TranscriptSegment(source: .me, text: "Frase \(number)", start: Double(number), end: Double(number) + 1)], to: meeting.id)
        }
        let after = try TemporaryFolder()
        for end in ["", "-wal"] {
            let name = NocthlyDatabase.fileName + end
            try FileManager.default.copyItem(at: app.url.appending(path: name), to: after.url.appending(path: name))
        }
        let record = try #require(try await MeetingStore(database: NocthlyDatabase(folder: after.url)).record(id: meeting.id))
        #expect(record.segments.map(\.text) == (0..<20).map { "Frase \($0)" })
        #expect(record.meeting.endedAt == nil)
    }

    /// Less than this and SQLite may lose the last minutes when the power goes.
    @Test func everyWriteGoesToTheDisk() async throws {
        let values = try await database.writer.write { db in
            [try Int.fetchOne(db, sql: "PRAGMA synchronous"), try Int.fetchOne(db, sql: "PRAGMA fullfsync")]
        }
        #expect(values == [2, 1])
    }

    // MARK: How long meetings are kept

    @Test func meetingsLeaveAfterTheDaysThePersonChose() async throws {
        let meetings = MeetingStore(database: database), notes = NoteStore(database: database), settings = MutexBox(AppSettings())
        settings.withLock { $0.storage.keepsMeetings = false }
        let exporter = MeetingExporter(database: database, now: { .day(100) }) { settings.withLock { $0 } }
        let old = Meeting(title: "Velha", appName: "Zoom", startedAt: .day(60), endedAt: .day(60.1))
        let recent = Meeting(title: "Recente", appName: "Zoom", startedAt: .day(90), endedAt: .day(90.1))
        let running = Meeting(title: "Em curso", appName: "Zoom", startedAt: .day(10))
        for meeting in [old, recent, running] { try await meetings.save(meeting) }
        let image = try meetings.folder(for: old.id).appending(path: "a.jpg"), note = Note(body: "Resumo", meetingID: old.id)
        try pngBytes.write(to: image)
        try await notes.save(note)

        try await exporter.sync()
        #expect(try await meetings.meetings(in: nil, limit: 9).count == 3)
        settings.withLock { $0.meetings.keepsDays = 30 }
        try await exporter.sync()
        #expect(Set(try await meetings.meetings(in: nil, limit: 9).map(\.id)) == [recent.id, running.id])
        #expect(!FileManager.default.fileExists(atPath: image.path))
        let kept = try await notes.note(id: note.id)
        #expect(kept != nil && kept?.meetingID == nil)
    }

    /// "The files in your folder stay": first they have to be there.
    @Test func aMeetingOnlyLeavesAfterItsFolderIsWritten() async throws {
        let home = try TemporaryFolder(), settings = MutexBox(AppSettings()), meetings = MeetingStore(database: database)
        let drive = home.url.appending(path: "Drive")
        // The folder is not there: a file has its name.
        try home.write("x", to: "Drive")
        settings.withLock {
            $0.storage.folder = drive
            $0.meetings.keepsDays = 30
        }
        try await meetings.save(Meeting(title: "Velha", appName: "Zoom", startedAt: .day(1), endedAt: .day(1.1), summary: "Texto"))
        let exporter = MeetingExporter(database: database, now: { .day(100) }) { settings.withLock { $0 } }
        #expect(try await exporter.sync().written == 0)
        #expect(try await meetings.meetings(in: nil, limit: 9).count == 1)

        try FileManager.default.removeItem(at: drive)
        #expect(try await exporter.sync().written == 1)
        #expect(home.files.contains { $0.hasPrefix("Drive/") && $0.contains("Velha") })
        #expect(try await meetings.meetings(in: nil, limit: 9).isEmpty)
    }

    // MARK: What is written by itself

    @Test func meetingsOfBeforeAreOnlyWrittenWhenAsked() async throws {
        let home = try TemporaryFolder(), data = try TemporaryFolder(), settings = MutexBox(AppSettings())
        let database = try NocthlyDatabase(folder: data.url), meetings = MeetingStore(database: database)
        let usual = home.url.appending(path: "Usual")
        func exporter() -> MeetingExporter {
            MeetingExporter(database: database, now: { .day(50) }, usualFolder: usual) { settings.withLock { $0 } }
        }
        for (title, day) in [("Antiga", 40.0), ("Nova", 51)] {
            try await meetings.save(Meeting(title: title, appName: "Zoom", startedAt: .day(day), endedAt: .day(day + 0.1), summary: "Texto"))
        }
        #expect(try await exporter().sync().written == 1)
        #expect(home.files.allSatisfy { !$0.contains("Antiga") } && home.files.contains { $0.contains("Nova") })
        // Nor on the next launch.
        #expect(try await exporter().sync().written == 0)

        // Off and on again asks for all of them.
        settings.withLock { $0.storage.keepsMeetings = false }
        try await exporter().sync()
        settings.withLock { $0.storage.keepsMeetings = true }
        #expect(try await exporter().sync().written == 1)
        #expect(home.files.contains { $0.contains("Antiga") })
    }

    @Test func choosingAFolderAsksForAllOfThem() async throws {
        let home = try TemporaryFolder(), settings = MutexBox(AppSettings())
        let exporter = MeetingExporter(database: database, now: { .day(50) }, usualFolder: home.url.appending(path: "Usual")) { settings.withLock { $0 } }
        try await MeetingStore(database: database).save(Meeting(title: "Antiga", appName: "Zoom", startedAt: .day(1), endedAt: .day(1.1), summary: "Texto"))
        #expect(try await exporter.sync().written == 0)
        settings.withLock { $0.storage.folder = home.url.appending(path: "Escolhida") }
        #expect(try await exporter.sync().written == 1)
        #expect(home.files.contains { $0.hasPrefix("Escolhida/") && $0.contains("Antiga") })
    }

    // MARK: Taking everything away

    @Test func everythingGoesInTheExportButNoSecret() async throws {
        let home = try TemporaryFolder(), meetings = MeetingStore(database: database), notes = NoteStore(database: database)
        try await ProjectStore(database: database).save(Project(name: "Lançamento"))
        let meeting = Meeting(title: "Kickoff", appName: "Zoom", startedAt: .day(1), endedAt: .day(1.1), summary: "Vai na quinta")
        try await meetings.save(meeting)
        try await meetings.append([TranscriptSegment(source: .me, text: "molybdenum", start: 0, end: 1)], to: meeting.id)
        try pngBytes.write(to: meetings.folder(for: meeting.id).appending(path: "a.png"))
        try Data("som".utf8).write(to: meetings.folder(for: meeting.id).appending(path: "others.m4a"))
        try await meetings.save(MeetingShot(fileName: "a.png", time: 3), in: meeting.id)
        let image = try NoteAttachments(database: database).save(ImageAttachment(data: pngBytes, mimeType: "image/png"))
        for item in ["pão", "café"] { try await notes.save(Note(body: "# Compras\n\(item)\n![](\(image))")) }
        let talk = Conversation(title: "Sobre o preço"), conversations = ConversationStore(database: database)
        try await conversations.save(talk)
        try await conversations.save(ChatMessage(role: .user, parts: [.text("tungstenio")]), in: talk.id)
        _ = try await ClipStore(database: database).save(
            Clip(kind: .text, text: "copiado", byteCount: 7), payload: ClipPayload(items: [.init(representations: [.init(type: "public.utf8-plain-text", data: Data("copiado".utf8))])])
        )
        try await ConnectionStore(database: database).save(ConnectionConfig(
            name: "Servidor", transport: .stdio(command: "run", arguments: ["--key=segredo1"], environment: ["TOKEN": "segredo2"])
        ))
        let exporter = DataExporter(database: database, now: { .day(2) }) { AppSettings() }
        try home.write("meu", to: "meu.txt")

        let folder = try await exporter.export(to: home.url)
        let files = home.files, text = try files.filter { $0.hasSuffix(".md") || $0.hasSuffix(".json") }.map(home.read).joined()
        for word in ["Vai na quinta", "molybdenum", "Compras", "tungstenio", "copiado", "Lançamento", "Servidor"] { #expect(text.contains(word), "\(word)") }
        #expect(!text.contains("segredo"))
        #expect(files.filter { $0.hasSuffix(".png") }.count == 2)
        #expect(try files.filter { $0.hasSuffix("others.m4a") }.map(home.read) == ["som"])
        // Two notes with one name are two files, and what they show is beside them.
        let written = files.filter { $0.contains("Compras") }
        #expect(written.count == 2)
        #expect(try home.exists(String(#require(written.first).split(separator: "/").dropLast().joined(separator: "/")) + "/" + image))
        // Never over the last one.
        #expect(try await exporter.export(to: home.url) != folder)
        #expect(try home.read("meu.txt") == "meu")
    }

    @Test func whatTheAssistantKnowsGoesInWordsAPersonReads() async throws {
        let home = try TemporaryFolder(), launch = Project(name: "Lançamento")
        try await ProjectStore(database: database).save(launch)
        try await GlossaryStore(database: database).save(GlossaryTerm(term: "OKR", meaning: "Metas do trimestre", sounds: ["oquei erre"], projectID: launch.id))
        try await MemoryStore(database: database).save(Memory(text: "Prefere reuniões\nde manhã"))
        try await KnowledgeStore(database: database, files: nil).save(text: "Azul petróleo", titled: "Marca: cores", id: nil, projectID: nil)
        var settings = AppSettings()
        (settings.general.userName, settings.assistant.role, settings.ai.instructions) = ("Ana", "Cuido do produto", "Sem rodeios.")
        let folder = try await DataExporter(database: database) { [settings] in settings }.export(to: home.url)
        let place = "\(folder.lastPathComponent)/\(L("Assistente", "Assistant"))", page = try home.read("\(place)/\(L("Assistente", "Assistant")).md")
        for line in ["Ana", "Cuido do produto", "\nSem rodeios.\n", "- **OKR** (Lançamento): Metas do trimestre", "- Prefere reuniões de manhã\n", "- Marca: cores\n"] {
            #expect(page.contains(line), "\(line)")
        }
        #expect(try home.read("\(place)/\(L("Assistente", "Assistant")).json").contains("oquei erre"))
        #expect(try home.read("\(place)/\(L("Conhecimento", "Knowledge"))/Marca- cores.md") == "Azul petróleo")
    }

    @Test func aLongTextThatWasCopiedGoesWhole() async throws {
        let home = try TemporaryFolder(), whole = String(repeating: "a", count: 60_000) + "fim"
        let payload = ClipPayload(items: [.init(representations: [.init(type: "public.utf8-plain-text", data: Data(whole.utf8))])])
        let clip = try await ClipStore(database: database).save(Clip(kind: .text, text: String(whole.prefix(50_000))), payload: payload)
        _ = try await DataExporter(database: database) { AppSettings() }.export(to: home.url)
        let file = try #require(home.files.first { $0.hasSuffix("\(clip.id.uuidString).txt") })
        #expect(try home.read(file) == whole)
    }

    /// The app can be closed in the middle, and half of it with the name of the whole would be believed.
    @Test func anExportSaysSoWhileItIsNotWhole() async throws {
        let home = try TemporaryFolder(), during = MutexBox<[String]>([])
        try await NoteStore(database: database).save(Note(body: "Uma"))
        let exporter = DataExporter(database: database, now: { .day(2) }) {
            during.withLock { $0 = (try? FileManager.default.contentsOfDirectory(atPath: home.url.path)) ?? [] }
            return AppSettings()
        }
        let folder = try await exporter.export(to: home.url)
        let after = try FileManager.default.contentsOfDirectory(atPath: home.url.path)
        #expect(after == [folder.lastPathComponent])
        #expect(during.withLock { $0 } != after && during.withLock { $0.count } == 1)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "\(L("Notas", "Notes"))/Uma.md").path))
    }

    @Test func anExportThatFailsLeavesNothingBehind() async throws {
        let home = try TemporaryFolder()
        try home.write("não é uma pasta", to: "arquivo")
        let exporter = DataExporter(database: database) { AppSettings() }
        await #expect(throws: (any Error).self) { try await exporter.export(to: home.url.appending(path: "arquivo")) }
        try await MeetingStore(database: database).save(Meeting(title: "Kickoff", appName: "Zoom"))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await exporter.export(to: home.url)
        }
        await #expect(throws: (any Error).self) { try await cancelled.value }
        #expect(home.files == ["arquivo"])
    }
}
