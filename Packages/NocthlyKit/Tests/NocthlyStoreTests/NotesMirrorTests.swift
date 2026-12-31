import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct NotesMirrorTests {
    let app: TemporaryFolder
    let folder: TemporaryFolder
    let database: NocthlyDatabase
    let notes: NoteStore
    let mirror: NotesMirror

    init() throws {
        app = try TemporaryFolder()
        folder = try TemporaryFolder()
        database = try .inMemory(folder: app.url)
        notes = NoteStore(database: database)
        mirror = NotesMirror(database: database, folder: folder.url, delay: .milliseconds(1))
    }

    private func document(_ id: UUID, _ body: String) -> String { "---\nnocthly_id: \(id.uuidString)\n---\n\(body)\n" }

    /// A note that is already in the folder.
    private func mirrored(_ body: String) async throws -> Note {
        let note = Note(body: body, createdAt: Date(timeIntervalSinceNow: -900), updatedAt: Date(timeIntervalSinceNow: -900))
        try await notes.save(note)
        try await mirror.sync()
        return note
    }

    private func edit(_ note: Note, _ body: String) async throws {
        var note = note
        note.body = body
        note.updatedAt = Date()
        try await notes.save(note)
    }

    // MARK: App to folder

    @Test func createsOneFilePerNote() async throws {
        let plan = Note(body: "# Plano: Q1/Q2\nlinha", createdAt: .day(1)), again = Note(body: "Plano: Q1/Q2", createdAt: .day(2))
        for note in [plan, again, Note(body: "  \n", createdAt: .day(3))] { try await notes.save(note) }
        let report = try await mirror.sync()
        #expect(report.written == 2 && report.failures.isEmpty)
        #expect(folder.files == ["Plano- Q1-Q2 2.md", "Plano- Q1-Q2.md"])
        #expect(try folder.read("Plano- Q1-Q2.md") == document(plan.id, "# Plano: Q1/Q2\nlinha"))
        #expect(try await mirror.sync() == NotesMirror.Report(), "nothing left to do")
    }

    @Test func followsEditsAndTitles() async throws {
        let note = try await mirrored("Rascunho")
        try await edit(note, "Rascunho\nmais")
        #expect(try await mirror.sync().written == 1)
        #expect(folder.files == ["Rascunho.md"])

        try await edit(note, "Final\nmais")
        try await mirror.sync()
        #expect(folder.files == ["Final.md"])
        #expect(try folder.read("Final.md") == document(note.id, "Final\nmais"))

        try await edit(note, "FINAL")
        try await mirror.sync()
        #expect(folder.files == ["FINAL.md"])
    }

    @Test func neverOverwritesUnrelatedFiles() async throws {
        try folder.write("minha", to: "Plano.md")
        try folder.write("---\ntags: x\n---\n", to: "Novo.md")
        let note = try await mirrored("Plano")
        #expect(folder.files == ["Novo.md", "Plano 2.md", "Plano.md"])
        try await edit(note, "Novo")
        try await mirror.sync()
        #expect(folder.files == ["Novo 2.md", "Novo.md", "Plano.md"])
        try await notes.delete(id: note.id)
        #expect(try await mirror.sync().removed == 1)
        #expect(folder.files == ["Novo.md", "Plano.md"])
        #expect(try folder.read("Plano.md") == "minha")
        #expect(try await notes.notes().isEmpty, "files without an id are not imported")
    }

    @Test func deletingANoteRemovesOnlyFilesTheAppCreated() async throws {
        let id = UUID()
        try folder.write(document(id, "De fora"), to: "De fora.md")
        try await mirror.sync()
        let own = try await mirrored("Daqui")
        try await notes.delete(id: id)
        try await notes.delete(id: own.id)
        #expect(try await mirror.sync().removed == 1)
        #expect(folder.files == ["De fora.md"])
        // The file that stayed does not bring the note back, until someone edits it.
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(try await notes.notes().isEmpty)
        try folder.write(document(id, "De fora, editada"), to: "De fora.md")
        try await mirror.sync()
        #expect(try await notes.notes().map(\.body) == ["De fora, editada"])
    }

    @Test func undoingADeletionWritesTheFileAgain() async throws {
        let note = try await mirrored("Volta")
        try await notes.delete(id: note.id)
        try await mirror.sync()
        #expect(folder.files.isEmpty)
        try await notes.save(note)
        try await mirror.sync()
        #expect(folder.files == ["Volta.md"])
    }

    @Test func aMissingFileIsWrittenAgain() async throws {
        let note = try await mirrored("Plano")
        try FileManager.default.removeItem(at: folder.url.appending(path: "Plano.md"))
        try await mirror.sync()
        #expect(folder.files == ["Plano.md"])
        #expect(try await notes.notes() == [note])
    }

    // MARK: Folder to app

    @Test func externalEditsUpdateTheNote() async throws {
        let note = try await mirrored("Plano\num")
        let now = Date()
        try folder.write("---\ntags: [x]\nnocthly_id: \(note.id)\n---\nPlano novo\ndois\n", to: "Plano.md", age: 10)
        let report = try await mirror.sync()
        #expect(report.imported == 1 && report.written == 0)
        let updated = try #require(try await notes.note(id: note.id))
        #expect(updated.body == "Plano novo\ndois")
        #expect(abs(updated.updatedAt.timeIntervalSince(now) + 10) < 5)
        #expect(folder.files == ["Plano.md"], "the file is not renamed while another app has it open")

        // The other app's fields survive the app's next edit, which also applies the name.
        try await edit(updated, "Plano final")
        try await mirror.sync()
        #expect(folder.files == ["Plano final.md"])
        #expect(try folder.read("Plano final.md") == "---\ntags: [x]\nnocthly_id: \(note.id)\n---\nPlano final\n")
    }

    @Test func importsFilesThatCarryAnID() async throws {
        let id = UUID()
        let now = Date()
        try folder.write(document(id, "Nota de outro Mac"), to: "sub/pasta/qualquer nome.md", age: 100)
        #expect(try await mirror.sync().imported == 1)
        let note = try #require(try await notes.note(id: id))
        #expect(note.body == "Nota de outro Mac")
        #expect(abs(note.updatedAt.timeIntervalSince(now) + 100) < 5)
        #expect(note.createdAt <= note.updatedAt)
    }

    @Test func followsFilesThatWereRenamedOrMoved() async throws {
        let note = try await mirrored("Plano")
        try FileManager.default.createDirectory(at: folder.url.appending(path: "Projetos"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.url.appending(path: "Plano.md"), to: folder.url.appending(path: "Projetos/Meu nome.md"))
        #expect(try await mirror.sync().written == 0)
        try await edit(note, "Outro título")
        try await mirror.sync()
        #expect(folder.files == ["Projetos/Meu nome.md"], "a name chosen by the person stays")
        #expect(try folder.read("Projetos/Meu nome.md") == document(note.id, "Outro título"))
        try await notes.delete(id: note.id)
        try await mirror.sync()
        #expect(folder.files.isEmpty)
    }

    @Test func ignoresHiddenFoldersAndOtherFiles() async throws {
        let id = UUID()
        try folder.write(document(id, "lixo"), to: ".trash/lixo.md")
        try folder.write(document(id, "texto"), to: "nota.txt")
        try folder.write("---\nnocthly_id: x\n---\n", to: "ruim.md")
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(folder.files.count == 3)
    }

    @Test func aCopyOfAFileIsLeftAlone() async throws {
        let note = try await mirrored("Plano")
        try folder.write(document(note.id, "Plano copiado"), to: "A cópia.md")
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(try await notes.notes() == [note])
        #expect(try folder.read("A cópia.md") == document(note.id, "Plano copiado"))
    }

    @Test func waitsForAFileThatIsStillEmpty() async throws {
        let note = try await mirrored("Plano")
        try folder.write("", to: "Plano.md")
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(folder.files == ["Plano.md"])
        try folder.write(document(note.id, "Plano salvo"), to: "Plano.md")
        try await mirror.sync()
        #expect(try await notes.note(id: note.id)?.body == "Plano salvo")
    }

    @Test func waitsForAFileThatIsStillInTheCloud() async throws {
        let note = try await mirrored("Plano")
        try FileManager.default.moveItem(at: folder.url.appending(path: "Plano.md"), to: folder.url.appending(path: ".Plano.md.icloud"))
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(folder.files == [".Plano.md.icloud"], "another file would become a duplicate once it arrives")
        try FileManager.default.moveItem(at: folder.url.appending(path: ".Plano.md.icloud"), to: folder.url.appending(path: "Plano.md"))
        try folder.write(document(note.id, "Plano de outro Mac"), to: "Plano.md")
        try await mirror.sync()
        #expect(try await notes.note(id: note.id)?.body == "Plano de outro Mac")
    }

    @Test func aNoteDeletedWhileItsFileIsInTheCloudDoesNotComeBack() async throws {
        let note = try await mirrored("Plano")
        let file = folder.url.appending(path: "Plano.md"), placeholder = folder.url.appending(path: ".Plano.md.icloud")
        try FileManager.default.moveItem(at: file, to: placeholder)
        try await notes.delete(id: note.id)
        try await mirror.sync()
        try FileManager.default.moveItem(at: placeholder, to: file)
        try await mirror.sync()
        #expect(try await notes.notes().isEmpty)
        #expect(folder.files.isEmpty)
    }

    // MARK: Conflicts

    @Test func keepsBothVersionsWhenBothSidesChanged() async throws {
        let note = try await mirrored("Plano\noriginal")
        try folder.write(document(note.id, "Plano\nversão de fora"), to: "Plano.md", age: 5)
        try await edit(note, "Plano\nversão do app")
        let report = try await mirror.sync()
        #expect(report.conflicts == 1 && report.failures.isEmpty)

        #expect(try await notes.note(id: note.id)?.body == "Plano\nversão do app")
        #expect(try folder.read("Plano.md") == document(note.id, "Plano\nversão do app"))
        let mark = L("(conflito)", "(conflict)")
        let copy = try #require(try await notes.notes().first { $0.id != note.id })
        #expect(copy.body == "Plano \(mark)\nversão de fora")
        #expect(try folder.read("Plano \(mark).md") == document(copy.id, copy.body))
        #expect(try await mirror.sync() == NotesMirror.Report(), "the conflict is over")
    }

    @Test func theSameChangeOnBothSidesIsNotAConflict() async throws {
        let note = try await mirrored("Plano")
        try folder.write("---\r\nnocthly_id: \(note.id)\r\n---\r\nigual\r\nfim\r\n\r\n", to: "Plano.md")
        try await edit(note, "igual\nfim")
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(try await notes.notes().count == 1)
    }

    @Test func aFailedWriteDoesNotRepeatTheConflict() async throws {
        let note = try await mirrored("Plano")
        try folder.write(document(note.id, "de fora"), to: "Plano.md")
        try await edit(note, "do app")
        try await mirror.sync()
        // As if the app had stopped right after keeping the other version.
        try folder.write(document(note.id, "de fora"), to: "do app.md")
        try FileManager.default.removeItem(at: folder.url.appending(path: "Plano.md"), ifPresent: true)
        try await database.write([]) { db in
            try db.execute(sql: "UPDATE mirrored_note SET fingerprint = ? WHERE noteID = ?", arguments: [MirrorDocument.fingerprint(of: "de fora"), note.id])
        }
        let report = try await mirror.sync()
        #expect(report.conflicts == 0 && report.written == 1)
        #expect(try await notes.notes().count == 2)
    }

    @Test func anEditedFileWinsOverADeletedNote() async throws {
        let note = try await mirrored("Plano")
        try folder.write(document(note.id, "Plano editado fora"), to: "Plano.md")
        try await notes.delete(id: note.id)
        let report = try await mirror.sync()
        #expect(report.removed == 0 && report.imported == 1)
        #expect(try await notes.note(id: note.id)?.body == "Plano editado fora")
        try await notes.delete(id: note.id)
        #expect(try await mirror.sync().removed == 1, "it is still a file the app created")
    }

    @Test func aFolderFromAnotherDatabaseIsNotOverwritten() async throws {
        let note = Note(body: "versão do app")
        try await notes.save(note)
        try folder.write(document(note.id, "versão do arquivo"), to: "Nota.md")
        #expect(try await mirror.sync().conflicts == 1)
        #expect(try await notes.notes().count == 2)
        #expect(try folder.read("Nota.md") == document(note.id, "versão do app"))
    }

    // MARK: Images

    @Test func imagesFollowTheNote() async throws {
        let attachments = NoteAttachments(database: database)
        let path = try attachments.save(ImageAttachment(data: pngBytes, mimeType: "image/png"))
        let first = try await mirrored("Foto\n![](\(path))"), second = try await mirrored("Mesma foto\n![](\(path))")
        #expect(folder.exists(path))

        try await notes.delete(id: first.id)
        try await mirror.sync()
        #expect(folder.exists(path), "the other note still uses it")
        try await edit(second, "Sem foto")
        try await mirror.sync()
        #expect(!folder.exists(path))
        #expect(app.exists(path), "the app removes its own orphans later")
    }

    @Test func imagesAddedOutsideReachTheApp() async throws {
        let note = try await mirrored("Plano")
        try folder.write("img", to: "Attachments/de fora.png")
        try folder.write(document(note.id, "Plano\n![](Attachments/de%20fora.png)"), to: "Plano.md")
        try await mirror.sync()
        #expect(app.exists("Attachments/de fora.png"))
        try await notes.delete(id: note.id)
        try await mirror.sync()
        #expect(folder.files == ["Attachments/de fora.png"], "not a copy made by the app")
    }

    // MARK: Folder and automation

    @Test func anUnavailableFolderChangesNothing() async throws {
        let note = try await mirrored("Plano")
        let away = folder.url.appendingPathExtension("away")
        try FileManager.default.moveItem(at: folder.url, to: away)
        await #expect(throws: StoreError.mirrorFolderUnavailable(path: folder.url.resolvingSymlinksInPath().path)) { try await mirror.sync() }
        #expect(!FileManager.default.fileExists(atPath: folder.url.path))
        #expect(try await notes.notes() == [note])
        try FileManager.default.moveItem(at: away, to: folder.url)
        #expect(try await mirror.sync() == NotesMirror.Report())
    }

    /// The app chooses the same folder again after sleep, when a drive may be back.
    @Test func choosingAFolderThatFailedTriesItAgain() async throws {
        let away = folder.url.appendingPathExtension("away")
        try await notes.save(Note(body: "Plano"))
        try FileManager.default.moveItem(at: folder.url, to: away)
        await mirror.start()
        for await status in mirror.status() {
            if case .failed = status { break }
        }
        try FileManager.default.moveItem(at: away, to: folder.url)
        await mirror.setFolder(folder.url)
        for _ in 0..<5_000 where folder.files.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(folder.files == ["Plano.md"])
        await mirror.stop()
    }

    @Test func turningItOffLeavesTheFiles() async throws {
        let note = try await mirrored("Plano")
        await mirror.setFolder(nil)
        try await edit(note, "Plano\neditado")
        #expect(try await mirror.sync() == NotesMirror.Report())
        #expect(try folder.read("Plano.md") == document(note.id, "Plano"))
        await mirror.setFolder(folder.url)
        #expect(try await mirror.sync().written == 1)
    }

    @Test func syncsByItselfAfterStarting() async throws {
        await mirror.start()
        try await notes.save(Note(body: "Automática"))
        for _ in 0..<5_000 where folder.files != ["Automática.md"] { try await Task.sleep(for: .milliseconds(10)) }
        #expect(folder.files == ["Automática.md"])
        for await status in mirror.status() {
            guard case .synced = status else { continue }
            break
        }
        await mirror.stop()
    }

    @Test func simultaneousSyncsDoNotDuplicate() async throws {
        for index in 0..<20 { try await notes.save(Note(body: "Nota \(index % 5)")) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<8 {
                group.addTask { try await mirror.sync() }
                group.addTask { try await notes.save(Note(body: "Extra \(index)")) }
            }
            try await group.waitForAll()
        }
        try await mirror.sync()
        #expect(folder.files.count == 28)
        #expect(try await notes.notes().count == 28)
        #expect(Set(folder.files.prefix(4)) == ["Extra 0.md", "Extra 1.md", "Extra 2.md", "Extra 3.md"])
    }
}

private extension FileManager {
    func removeItem(at url: URL, ifPresent: Bool) throws {
        if fileExists(atPath: url.path) || !ifPresent { try removeItem(at: url) }
    }
}
