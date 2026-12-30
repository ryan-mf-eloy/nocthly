import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct NoteAttachmentsTests {
    let folder: TemporaryFolder
    let database: NocthlyDatabase
    let attachments: NoteAttachments

    init() throws {
        folder = try TemporaryFolder()
        database = try .inMemory(folder: folder.url)
        attachments = NoteAttachments(database: database)
    }

    @Test func savesWithARelativePath() throws {
        let path = try attachments.save(ImageAttachment(data: pngBytes, mimeType: "image/png"))
        #expect(path.hasPrefix("Attachments/") && path.hasSuffix(".png"))
        let url = try #require(attachments.url(for: path))
        #expect(try Data(contentsOf: url) == pngBytes)
        #expect(try permissions(of: folder.url.appending(path: "Attachments")) == 0o700)
        #expect(try attachments.save(ImageAttachment(data: pngBytes, mimeType: "image/png")) != path)
    }

    @Test func refusesWhatIsNotAnImage() {
        #expect(throws: StoreError.unsupportedImage(mimeType: "text/html")) {
            try attachments.save(ImageAttachment(data: pngBytes, mimeType: "text/html"))
        }
    }

    @Test(arguments: ["https://a.com/x.png", "Attachments/../nocthly.sqlite", "Attachments/%2E%2E/x", "Attachments/a%2Fb.png", "Attachments/", "/etc/passwd", "Attachments/.oculto"])
    func pathsStayInsideTheFolder(path: String) {
        #expect(attachments.url(for: path) == nil)
    }

    @Test func orphansAreFoundByName() async throws {
        let names = ["usada.png", "com espaço.png", "em html.png", "sobra.png"]
        for name in names { try folder.write("x", to: "Attachments/\(name)", age: 100) }
        try folder.write("x", to: "Attachments/recente.png")
        let notes = NoteStore(database: database)
        try await notes.save(Note(body: "![](Attachments/usada.png)\n![](Attachments/com%20espa%C3%A7o.png)"))
        try await notes.save(Note(body: "<img src=\"Attachments/em html.png\">"))
        #expect(try await attachments.removeOrphans(olderThan: 50) == 1)
        #expect(folder.files == ["Attachments/com espaço.png", "Attachments/em html.png", "Attachments/recente.png", "Attachments/usada.png"])
    }
}
