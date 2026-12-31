import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct AttachmentStoreTests {
    private let app: TemporaryFolder
    private let database: NocthlyDatabase
    private let store: AttachmentStore
    private let file = FileAttachment(name: "Relatório.pdf", kind: .document, mimeType: "application/pdf", byteCount: 3)

    init() throws {
        app = try TemporaryFolder()
        database = try NocthlyDatabase(folder: app.url.appending(path: "App"))
        store = AttachmentStore(database: database)
        try app.write("pdf", to: "Mesa/Relatório.pdf")
    }

    private var original: URL { app.url.appending(path: "Mesa/Relatório.pdf") }
    private func path(_ file: FileAttachment, _ name: String) -> String { "App/Files/\(file.id.uuidString)/\(name)" }

    private func conversation(with files: [FileAttachment], in conversations: ConversationStore) async throws -> (Conversation, ChatMessage) {
        let conversation = Conversation(title: "T"), question = ChatMessage.user("O que diz?", files: files)
        try await conversations.save(conversation)
        try await conversations.save(question, in: conversation.id)
        return (conversation, question)
    }

    @Test func theCopyOutlivesTheOriginal() async throws {
        try await store.add(file, from: original)
        try FileManager.default.removeItem(at: original)
        let copy = try #require(await store.url(for: file.id))
        #expect(copy.lastPathComponent == file.name)
        #expect(try app.read(path(file, file.name)) == "pdf")
        #expect(try permissions(of: copy) == 0o600)
        #expect(try permissions(of: copy.deletingLastPathComponent()) == 0o700)
        #expect(await store.url(for: UUID()) == nil)
        try await store.delete(id: file.id)
        #expect(await store.url(for: file.id) == nil)
    }

    @Test func whatWasReadStaysBesideTheFile() async throws {
        try await store.add(file, from: original)
        #expect(try await store.content(of: file.id) == nil)
        let content = FileContent(text: "olá", images: [ImageAttachment(data: pngBytes, mimeType: "image/png")], isPartial: true)
        try await store.save(content, of: file.id)
        #expect(try await store.content(of: file.id) == content)
        #expect(try permissions(of: app.url.appending(path: path(file, ".content"))) == 0o600)
        #expect(await store.url(for: file.id)?.lastPathComponent == file.name)
        // The file went away while it was being read.
        try await store.delete(id: file.id)
        await #expect(throws: (any Error).self) { try await store.save(content, of: file.id) }
        #expect(!app.exists("App/Files/\(file.id.uuidString)"))
    }

    @Test func aFailedCopyLeavesNothing() async throws {
        await #expect(throws: (any Error).self) { try await store.add(file, from: app.url.appending(path: "gone.pdf")) }
        #expect(!app.exists("App/Files/\(file.id.uuidString)"))
    }

    @Test(arguments: ["../../escape.txt", ".content", ""])
    func namesStayInsideTheFolder(_ name: String) async throws {
        var file = file
        file.name = name
        try await store.add(file, from: original)
        let copy = try #require(await store.url(for: file.id))
        #expect(copy.deletingLastPathComponent().lastPathComponent == file.id.uuidString)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "pdf")
    }

    @Test func aLinkIsCopiedAsWhatItLeadsTo() async throws {
        let link = app.url.appending(path: "Mesa/link.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        try await store.add(file, from: link)
        try FileManager.default.removeItem(at: original)
        #expect(try app.read(path(file, file.name)) == "pdf")
    }

    // MARK: Leaving

    @Test func onlyFilesWithoutAMessageAreOrphans() async throws {
        let other = FileAttachment(name: "b.pdf", kind: .document, mimeType: "application/pdf")
        try await store.add(file, from: original)
        try await store.add(other, from: original)
        _ = try await conversation(with: [file], in: ConversationStore(database: database))
        #expect(try await database.removeOrphanedFiles() == 0, "too recent to be sure")
        #expect(try await database.removeOrphanedFiles(olderThan: 0) == 1)
        #expect(await store.url(for: file.id) != nil)
        #expect(await store.url(for: other.id) == nil)
    }

    @Test func theyLeaveWithTheConversation() async throws {
        let conversations = ConversationStore(database: database, undoTime: .zero), other = FileAttachment(name: "b.pdf", kind: .document, mimeType: "application/pdf")
        try await store.add(file, from: original)
        try await store.add(other, from: original)
        let (conversation, _) = try await conversation(with: [file], in: conversations)
        try await conversations.delete(id: conversation.id)
        while await store.url(for: file.id) != nil { try await Task.sleep(for: .milliseconds(5)) }
        // One that waits in the field is not part of it.
        #expect(await store.url(for: other.id) != nil)
    }

    @Test func undoBringsThemBack() async throws {
        let conversations = ConversationStore(database: database, undoTime: .milliseconds(1))
        try await store.add(file, from: original)
        let (conversation, question) = try await conversation(with: [file], in: conversations)
        let ids = try await database.read { try AttachmentStore.files(of: conversation.id, $0) }
        #expect(ids == [file.id])
        try await ConversationStore(database: database, undoTime: .seconds(3600)).delete(id: conversation.id)
        try await conversations.save(conversation)
        try await conversations.save(question, in: conversation.id)
        #expect(try await store.removeOrphans(among: ids, olderThan: 0) == 0)
        #expect(await store.url(for: file.id) != nil)
    }

    @Test(arguments: [DataScope.conversations, .everything])
    func eraseTakesThem(_ scope: DataScope) async throws {
        try await store.add(file, from: original)
        _ = try await conversation(with: [file], in: ConversationStore(database: database))
        try await DataEraser(database: database).erase(.notes)
        #expect(await store.url(for: file.id) != nil)
        try await DataEraser(database: database).erase(scope)
        #expect(!app.exists("App/Files"))
    }

    @Test func theExportHasThem() async throws {
        let home = try TemporaryFolder()
        try await store.add(file, from: original)
        try await store.save(FileContent(text: "lido"), of: file.id)
        _ = try await conversation(with: [file, file], in: ConversationStore(database: database))
        _ = try await DataExporter(database: database) { AppSettings() }.export(to: home.url)
        let written = home.files.filter { $0.contains(file.id.uuidString) }
        #expect(written.count == 1)
        #expect(try written.map(home.read) == ["pdf"])
        #expect(written.first?.hasSuffix("/\(file.id.uuidString)/\(file.name)") == true)
    }
}
