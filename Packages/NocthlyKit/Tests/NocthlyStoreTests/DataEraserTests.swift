import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

struct DataEraserTests {
    let app: TemporaryFolder
    let database: NocthlyDatabase

    init() async throws {
        app = try TemporaryFolder()
        database = try NocthlyDatabase(folder: app.url)
        let conversation = Conversation(title: "segredoconversa")
        try await ConversationStore(database: database).save(conversation)
        try await ConversationStore(database: database).save(.user("segredomensagem"), in: conversation.id)
        let meeting = Meeting(title: "segredoreuniao", appName: "Zoom", event: LinkedEvent(id: "segredoid", title: "segredoevento", start: .now, end: .now)), meetings = MeetingStore(database: database)
        try await meetings.save(meeting)
        try await meetings.append([TranscriptSegment(source: .me, text: "segredotranscrito", start: 0, end: 1)], to: meeting.id)
        try pngBytes.write(to: meetings.folder(for: meeting.id).appending(path: "1.png"))
        let image = try NoteAttachments(database: database).save(ImageAttachment(data: pngBytes, mimeType: "image/png"))
        for index in 0..<3 {
            try await NoteStore(database: database).save(Note(body: "segredonota \(index)\n![](\(image))", meetingID: meeting.id))
        }
        try app.write("captura", to: "Fora/captura.png")
        try await CaptureStore(database: database).save(
            CaptureItem(kind: .screenshot, fileURL: app.url.appending(path: "Fora/captura.png"), pixelWidth: 1, pixelHeight: 1, recognizedText: "segredocaptura")
        )
        try await ConnectionStore(database: database).save(ConnectionConfig(name: "segredoconexao", transport: .stdio(command: "x", arguments: [], environment: [:])))
        try await ProjectStore(database: database).save(Project(name: "segredoprojeto", symbol: "folder", colorHex: "#FFFFFF"))
        try await ClipStore(database: database).save(
            Clip(kind: .image, text: "segredocopiado"),
            payload: ClipPayload(items: [.init(representations: [.init(type: "public.png", data: pngBytes)])])
        )
        try await GlossaryStore(database: database).save(GlossaryTerm(term: "segredotermo"))
        try await MemoryStore(database: database).save(Memory(text: "segredomemoria"))
        try await KnowledgeStore(database: database, files: nil).save(text: "segredoconhecimento", titled: "segredotexto", id: nil, projectID: nil)
    }

    /// Everything SQLite keeps on disk.
    private func storedBytes() throws -> Data {
        try ["", "-wal"].reduce(into: Data()) { data, suffix in
            let file = app.url.appending(path: NocthlyDatabase.fileName + suffix)
            if FileManager.default.fileExists(atPath: file.path) { data.append(try Data(contentsOf: file)) }
        }
    }

    /// What a crash left of a recording would come back as a video at the next launch.
    @Test(arguments: DataScope.allCases)
    func onlyEverythingTakesTheUnfinishedRecordings(scope: DataScope) async throws {
        let calls = MutexBox(0)
        try await DataEraser(database: database, forgetRecordings: { calls.withLock { $0 += 1 } }).erase(scope)
        #expect(calls.withLock { $0 } == (scope == .everything ? 1 : 0))
    }

    /// A calendar that was signed in to counts as a connection, and leaves with the rest.
    @Test func erasingEverythingSignsOutOfTheCalendars() async throws {
        let store = CalendarAccountStore(database: database)
        try await store.save(SavedCalendarAccount(route: .outlook, name: "segredoagenda@example.com"))
        let calendars = Calendars()
        let eraser = DataEraser(database: database, calendars: calendars)
        #expect(try await eraser.count().connections == 2)
        try await eraser.erase(.clips)
        #expect(calendars.signedOut.withLock { $0 } == 0)
        try await eraser.erase(.everything)
        #expect(calendars.signedOut.withLock { $0 } == 1)
        #expect(try await store.accounts().isEmpty)
        #expect(try storedBytes().range(of: Data("segredoagenda".utf8)) == nil)
    }

    /// One that could not be signed out of stays in the list, to be tried again.
    @Test func aCalendarThatResistsStays() async throws {
        let store = CalendarAccountStore(database: database)
        try await store.save(SavedCalendarAccount(route: .outlook, name: "luiza@example.com"))
        await #expect(throws: CocoaError.self) {
            try await DataEraser(database: database, calendars: Calendars(resists: true)).erase(.everything)
        }
        #expect(try await store.accounts().count == 1)
    }

    private final class Calendars: CalendarConnecting {
        let signedOut = MutexBox(0)
        let resists: Bool
        let routes: [CalendarAccount.Route] = []
        init(resists: Bool = false) { self.resists = resists }
        func signIn(_ route: CalendarAccount.Route, again accountID: String?) -> String { "" }
        func remove(_ accountID: String) {}
        func removeAll() throws {
            if resists { throw CocoaError(.fileWriteUnknown) }
            signedOut.withLock { $0 += 1 }
        }
    }

    @Test func countsEachScope() async throws {
        let count = try await DataEraser(database: database).count()
        #expect(count == StoredDataCount(conversations: 1, meetings: 1, notes: 3, captures: 1, connections: 1, clips: 1, projects: 1, terms: 1, memories: 1, knowledge: 1))
        #expect(DataScope.allCases.map { count[$0] } == [1, 1, 3, 1, 3, 12])
    }

    @Test func erasesConversations() async throws {
        let changes = ConversationStore(database: database).changes()
        try await DataEraser(database: database).erase(.conversations)
        #expect(await receivesChange(changes))
        #expect(try await DataEraser(database: database).count() == StoredDataCount(meetings: 1, notes: 3, captures: 1, connections: 1, clips: 1, projects: 1, terms: 1, memories: 1, knowledge: 1))
        #expect(try await database.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM message") } == 0)
        #expect(try storedBytes().range(of: Data("segredomensagem".utf8)) == nil)
    }

    /// The first notice comes while the files are still there, and a question being written would keep its own.
    @Test func tellsWhenTheFilesOfTheConversationsAreGone() async throws {
        let files = AttachmentStore(database: database), source = try TemporaryFolder()
        let original = source.url.appending(path: "a.txt"), file = FileAttachment(name: "a.txt", kind: .text, mimeType: "text/plain")
        try Data("texto".utf8).write(to: original)
        try await files.add(file, from: original)
        let changes = ConversationStore(database: database).changes()
        let isGone = Task {
            for await _ in changes where await files.url(for: file.id) == nil { return true }
            return false
        }
        try await DataEraser(database: database).erase(.conversations)
        let limit = Task {
            try await Task.sleep(for: .seconds(10))
            isGone.cancel()
        }
        #expect(await isGone.value)
        limit.cancel()
    }

    @Test func erasesWhatWasCopiedWithItsFiles() async throws {
        #expect(app.exists("Clips"))
        try await DataEraser(database: database).erase(.clips)
        let left = try await DataEraser(database: database).count()
        #expect(left == StoredDataCount(conversations: 1, meetings: 1, notes: 3, captures: 1, connections: 1, projects: 1, terms: 1, memories: 1, knowledge: 1))
        #expect(!app.exists("Clips"))
        #expect(try storedBytes().range(of: Data("segredocopiado".utf8)) == nil)
    }

    @Test func erasesWhatTheAssistantKnows() async throws {
        let changes = MemoryStore(database: database).changes()
        try await DataEraser(database: database).erase(.personal)
        #expect(await receivesChange(changes))
        let left = try await DataEraser(database: database).count()
        #expect(left == StoredDataCount(conversations: 1, meetings: 1, notes: 3, captures: 1, connections: 1, clips: 1, projects: 1))
        #expect(try await KnowledgeStore(database: database, files: nil).search("segredoconhecimento", in: nil, limit: 1).isEmpty)
        for word in ["segredotermo", "segredomemoria", "segredoconhecimento", "segredotexto"] {
            #expect(try storedBytes().range(of: Data(word.utf8)) == nil, "\(word)")
        }
    }

    @Test func erasesMeetingsWithTheirFiles() async throws {
        try await DataEraser(database: database).erase(.meetings)
        #expect(try await DataEraser(database: database).count() == StoredDataCount(conversations: 1, notes: 3, captures: 1, connections: 1, clips: 1, projects: 1, terms: 1, memories: 1, knowledge: 1))
        #expect(!app.exists("Meetings"))
        #expect(try await NoteStore(database: database).notes().allSatisfy { $0.meetingID == nil })
        #expect(try await MeetingStore(database: database).search("segredotranscrito", limit: 1).isEmpty)
        #expect(try storedBytes().range(of: Data("segredotranscrito".utf8)) == nil)
    }

    @Test func erasesNotesAndTheirMirroredFiles() async throws {
        let folder = try TemporaryFolder()
        try folder.write("minha", to: "minha.md")
        let mirror = NotesMirror(database: database, folder: folder.url)
        #expect(try await mirror.sync().written == 3)
        try await DataEraser(database: database, mirror: mirror).erase(.notes)
        #expect(try await DataEraser(database: database).count().notes == 0)
        #expect(!app.exists("Attachments"))
        #expect(folder.files == ["minha.md"])
        try await mirror.sync()
        #expect(try await NoteStore(database: database).notes().isEmpty)
        #expect(try storedBytes().range(of: Data("segredonota".utf8)) == nil)
    }

    @Test func erasesEverythingButTheFilesOfThePerson() async throws {
        let connections = try await FakeConnections(ConnectionStore(database: database).connections())
        try await DataEraser(database: database, connections: connections).erase(.everything)
        #expect(try await DataEraser(database: database).count() == StoredDataCount())
        #expect(connections.items.withLock { $0.isEmpty })
        #expect(app.exists("Fora/captura.png"))
        #expect(try storedBytes().range(of: Data("segredo".utf8)) == nil)

        // The database is still usable.
        try await NoteStore(database: database).save(Note(body: "recomeço"))
        #expect(try await NoteStore(database: database).search("recomeco", limit: 1).count == 1)
    }
}

extension DataEraserTests {
    @Test func erasedNotesDoNotReturnFromFilesThatStay() async throws {
        let folder = try TemporaryFolder(), old = try TemporaryFolder()
        let foreign = "---\nnocthly_id: \(UUID().uuidString)\n---\nDe outro Mac\n"
        try folder.write(foreign, to: "De outro Mac.md")
        let mirror = NotesMirror(database: database, folder: old.url)
        try await mirror.sync()
        await mirror.setFolder(folder.url)
        try await mirror.sync()

        try await DataEraser(database: database, mirror: mirror).erase(.everything)
        try await mirror.sync()
        #expect(try await NoteStore(database: database).notes().isEmpty)
        #expect(folder.files == ["De outro Mac.md"])
        #expect(old.files.count == 4, "a folder no longer in use is not touched")
        #expect(try await database.read { try String.fetchAll($0, sql: "SELECT path FROM mirrored_note") } == ["De outro Mac.md"])
    }
}

extension DataEraserTests {
    @Test func aFileEditedSinceTheLastSyncDoesNotBringItsNoteBack() async throws {
        let folder = try TemporaryFolder(), mirror = NotesMirror(database: database, folder: folder.url)
        try await mirror.sync()
        let note = try #require(try await NoteStore(database: database).notes().first { $0.title == "segredonota 0" })
        #expect(folder.exists("segredonota 0.md"))
        try folder.write("---\nnocthly_id: \(note.id)\n---\neditada fora\n", to: "segredonota 0.md")
        try await DataEraser(database: database, mirror: mirror).erase(.notes)
        try await mirror.sync()
        #expect(try await NoteStore(database: database).notes().isEmpty)
        #expect(folder.files.isEmpty)
    }

    @Test func oneConnectionThatResistsDoesNotKeepTheRest() async throws {
        let connections = try await FakeConnections(ConnectionStore(database: database).connections(), fails: true)
        await #expect(throws: CocoaError.self) { try await DataEraser(database: database, connections: connections).erase(.everything) }
        #expect(try await DataEraser(database: database).count() == StoredDataCount(connections: 1), "it can be tried again")
        #expect(!app.exists("Attachments") && !app.exists("Meetings"))
    }

    @Test func everythingIncludesADatabasePutAside() async throws {
        let kept = "damaged-1-\(NocthlyDatabase.fileName)"
        for name in [kept, kept + "-wal"] { try app.write("segredo", to: name) }
        try await DataEraser(database: database).erase(.conversations)
        #expect(app.exists(kept), "its notes and meetings may still be recovered")
        try await DataEraser(database: database).erase(.everything)
        #expect(!app.exists(kept) && !app.exists(kept + "-wal"))
        #expect(app.exists(NocthlyDatabase.fileName))
    }
}

private final class FakeConnections: ConnectionManaging {
    let items: MutexBox<[ConnectionConfig]>
    private let fails: Bool
    init(_ items: [ConnectionConfig], fails: Bool = false) {
        self.items = MutexBox(items)
        self.fails = fails
    }
    func states() -> AsyncStream<[ConnectionState]> { AsyncStream { $0.finish() } }
    func currentStates() -> [ConnectionState] { items.withLock { $0 }.map { ConnectionState(config: $0, status: .disconnected) } }
    func save(_ config: ConnectionConfig, secret: String?) {}
    func remove(id: UUID) throws {
        if fails { throw CocoaError(.userCancelled) }
        items.withLock { $0.removeAll { $0.id == id } }
    }
    func connect(id: UUID) {}
    func disconnect(id: UUID) {}
    func appResource(uri: String, connectionID: UUID) -> AppResource { AppResource(html: "") }
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) -> ToolResult { .text("", callID: "") }
    func tools() -> [ToolDescriptor] { [] }
    func call(_ call: ToolCall) -> ToolResult { .text("", callID: call.id) }
}
