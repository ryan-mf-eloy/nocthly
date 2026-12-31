import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

/// Reads plain text, as the real reader reads everything else.
private final class TextReader: FileReading {
    let reads = MutexBox<[String]>([])
    /// Held until something is sent.
    let gate: MutexBox<AsyncStream<Void>?>

    init(gate: AsyncStream<Void>? = nil) { self.gate = MutexBox(gate) }

    func describe(_ url: URL) throws -> FileAttachment {
        let kind: FileAttachment.Kind = switch url.pathExtension {
        case "md", "txt", "swift": .text
        case "pdf": .document
        case "tile": .image
        default: throw FileReadingError.unsupported
        }
        return FileAttachment(name: url.lastPathComponent, kind: kind, mimeType: "text/plain")
    }

    func read(_ url: URL) async throws -> FileContent {
        reads.withLock { $0.append(url.lastPathComponent) }
        if let gate = gate.withLock({ $0 }) { for await _ in gate { break } }
        let text = try String(contentsOf: url, encoding: .utf8)
        if text == "senha" { throw FileReadingError.locked }
        if text.isEmpty { throw FileReadingError.empty }
        return FileContent(text: text)
    }
}

struct KnowledgeTests {
    let folder: TemporaryFolder
    let database: NocthlyDatabase
    private let reader = TextReader()

    init() throws {
        folder = try TemporaryFolder()
        database = try .inMemory()
    }

    /// Searching waits for the reading however long it takes, so that no test depends on how fast the computer is.
    private func store(_ limits: KnowledgeLimits = KnowledgeLimits(), reader: TextReader? = nil, now: @escaping @Sendable () -> Date = { Date() }) -> KnowledgeStore {
        KnowledgeStore(database: database, files: reader ?? self.reader, limits: limits, patience: .seconds(120), now: now)
    }

    private func source(_ store: KnowledgeStore) async throws -> KnowledgeSource { try #require(try await store.sources(in: nil).first) }

    @Test func aFolderIsReadAndFoundWithWhereItWas() async throws {
        try folder.write("# Marca\n\n## Cores\n\nO azul petróleo é a cor principal.\n\n## Letras\n\nSem serifa.", to: "guia/marca.md")
        try folder.write("O contrato vence em março.", to: "contrato.txt")
        let store = store()
        try await store.add(folder.url, projectID: nil)
        await store.refresh()
        let read = try await source(store)
        #expect(read.kind == .folder && read.state == .ready && read.fileCount == 2 && read.skippedCount == 0)
        #expect(read.title == folder.url.lastPathComponent)

        let hits = try await store.search("cor petroleo", in: nil, limit: 5)
        #expect(hits.first?.text == "O azul petróleo é a cor principal.")
        #expect(hits.first?.place == "guia/marca.md › Cores")
        #expect(hits.first?.sourceTitle == read.title)
        // The name of the file and the heading are words of the passage too.
        #expect(try await store.search("letras marca", in: nil, limit: 5).first?.text == "Sem serifa.")
    }

    @Test func aQuestionFindsWhatHasSomeOfItsWords() async throws {
        let store = store()
        try await store.save(text: "O reembolso sai em cinco dias úteis.", titled: "Política", id: nil, projectID: nil)
        try await store.save(text: "O almoço é por conta da casa.", titled: "Avisos", id: nil, projectID: nil)
        #expect(try await store.search("em quanto tempo sai o reembolso do cliente?", in: nil, limit: 5).first?.sourceTitle == "Política")
        #expect(try await store.search("zzz", in: nil, limit: 5).isEmpty)
        #expect(try await store.search("🚀", in: nil, limit: 5).isEmpty)
    }

    @Test func whatHasEveryWordComesFirst() async throws {
        let store = store()
        try await store.save(text: "Preço, preço, preço, preço.", titled: "A", id: nil, projectID: nil)
        try await store.save(text: "O preço do plano anual subiu depois de uma longa conversa sobre outras coisas que não vêm ao caso.", titled: "B", id: nil, projectID: nil)
        #expect(try await store.search("preço plano", in: nil, limit: 5).map(\.sourceTitle) == ["B", "A"])
        #expect(try await store.search("preço plano", in: nil, limit: 1).map(\.sourceTitle) == ["B"])
    }

    @Test func aProjectSearchesItsOwnAndThoseOfEverywhere() async throws {
        let launch = Project(name: "Lançamento", symbol: "airplane", colorHex: "#7C7CFF"), other = Project(name: "Outro", symbol: "folder", colorHex: "#FFFFFF")
        for project in [launch, other] { try await ProjectStore(database: database).save(project) }
        let store = store()
        for (title, project) in [("geral", nil), ("dele", launch.id), ("alheio", other.id)] as [(String, UUID?)] {
            try await store.save(text: "O orçamento é este.", titled: title, id: nil, projectID: project)
        }
        #expect(Set(try await store.search("orçamento", in: launch.id, limit: 9).map(\.sourceTitle)) == ["geral", "dele"])
        #expect(Set(try await store.search("nada orçamento", in: launch.id, limit: 9).map(\.sourceTitle)) == ["geral", "dele"])
        #expect(try await store.search("orçamento", in: nil, limit: 9).count == 3)
        #expect(Set(try await store.sources(in: other.id).map(\.title)) == ["geral", "alheio"])
    }

    @Test func onlyWhatChangedIsReadAgain() async throws {
        for name in ["a.md", "b.md", "c.md"] { try folder.write("texto \(name)", to: name, age: 100) }
        let store = store()
        try await store.add(folder.url, projectID: nil)
        await store.refresh()
        reader.reads.withLock { $0 = [] }

        let changes = store.changes()
        await store.refresh()
        #expect(reader.reads.withLock { $0 }.isEmpty)
        #expect(await !receivesChange(changes), "looking at what did not change moves nothing")

        try folder.write("cobalto", to: "b.md", age: 10)
        try FileManager.default.removeItem(at: folder.url.appending(path: "c.md"))
        await store.refresh()
        #expect(reader.reads.withLock { $0 } == ["b.md"])
        #expect(try await source(store).fileCount == 2)
        #expect(try await store.search("cobalto", in: nil, limit: 5).count == 1)
        #expect(try await store.search("texto", in: nil, limit: 5).map(\.place) == ["a.md"])
    }

    @Test func aSearchReadsWhatChangedBeforeItAnswersAndNotEachTime() async throws {
        let clock = MutexBox(Date.day(0)), store = store { clock.withLock { $0 } }
        try folder.write("antes", to: "a.md", age: 100)
        try await store.add(folder.url, projectID: nil)
        #expect(try await store.search("antes", in: nil, limit: 5).count == 1)
        try folder.write("depois", to: "a.md", age: 10)
        #expect(try await store.search("depois", in: nil, limit: 5).isEmpty, "several searches of one answer look at the disk once")
        clock.withLock { $0 += 61 }
        #expect(try await store.search("depois", in: nil, limit: 5).count == 1)
    }

    /// A folder that was just added takes long, and the answer does not wait for all of it.
    @Test func aSearchAnswersWithWhatThereIsWhileAFolderIsRead() async throws {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let slow = TextReader(gate: gate), store = KnowledgeStore(database: database, files: slow, limits: KnowledgeLimits(), patience: .milliseconds(1))
        try folder.write("texto", to: "a.md")
        try await store.save(text: "O prazo é março.", titled: "Notas", id: nil, projectID: nil)
        try await store.add(folder.url, projectID: nil)
        #expect(try await store.search("prazo", in: nil, limit: 5).count == 1)
        open.finish()
        await store.refresh()
        #expect(try await store.sources(in: nil).allSatisfy { $0.state == .ready })
    }

    @Test func goesOnWhereTheAppWasClosed() async throws {
        for name in ["a.md", "b.md"] { try folder.write("texto", to: name, age: 100) }
        let first = store()
        try await first.add(folder.url, projectID: nil)
        await first.refresh()
        // As it is after quitting between the first file and the second.
        try await database.write([]) { db in
            try db.execute(sql: "DELETE FROM knowledge_file WHERE path = 'b.md'")
            try db.execute(sql: "UPDATE knowledge SET state = ?", arguments: [try JSONColumn.encode(KnowledgeSource.State.reading(done: 1, total: 2))])
        }
        let again = TextReader(), second = store(reader: again)
        await second.refresh()
        #expect(again.reads.withLock { $0 } == ["b.md"])
        #expect(try await source(second).state == .ready)
        #expect(try await source(second).fileCount == 2)
    }

    @Test func linksPackagesHiddenFilesAndPicturesAreNotRead() async throws {
        let outside = try TemporaryFolder()
        try outside.write("segredo de fora", to: "fora.md")
        for name in ["dentro.md", ".oculto.md", ".git/x.md", "App.app/x.md", "node_modules/x.md", "chave.pem", "foto.png", "arte.tile"] { try folder.write("segredo", to: name) }
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: "atalho.md"), withDestinationURL: outside.url.appending(path: "fora.md"))
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: "atalho"), withDestinationURL: outside.url)
        // One that goes round and round.
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: "volta"), withDestinationURL: folder.url)
        let store = store()
        try await store.add(folder.url, projectID: nil)
        await store.refresh()
        #expect(reader.reads.withLock { $0 } == ["dentro.md"])
        let read = try await source(store)
        #expect(read.fileCount == 1 && read.skippedCount == 0, "a picture is not a document that is missing")
    }

    @Test func tooMuchIsLeftOutAndSaid() async throws {
        for index in 0..<5 { try folder.write("texto \(index)", to: "\(index).md", age: Double(index) * 10) }
        try folder.write(String(repeating: "a", count: 200), to: "grande.md")
        var limits = KnowledgeLimits()
        (limits.files, limits.bytesPerFile) = (3, 100)
        let store = store(limits)
        try await store.add(folder.url, projectID: nil)
        await store.refresh()
        let read = try await source(store)
        #expect(read.state == .ready && read.fileCount == 3 && read.skippedCount == 3)
        #expect(Set(reader.reads.withLock { $0 }) == ["0.md", "1.md", "2.md"], "the last ones to change are the ones that matter")
    }

    /// Its new words take the place of the old ones.
    @Test func aFileThatChangesInAFullFolderStays() async throws {
        let clock = MutexBox(Date.day(0))
        try folder.write("um texto", to: "a.md", age: 100)
        try folder.write("outro texto", to: "b.md", age: 100)
        var limits = KnowledgeLimits()
        limits.passages = 2
        let store = store(limits) { clock.withLock { $0 } }
        try await store.add(folder.url, projectID: nil)
        await store.refresh()
        try folder.write("palavras novas", to: "b.md", age: 10)
        await store.refresh()
        #expect(try await store.search("novas", in: nil, limit: 5).count == 1)
        try folder.write("sem lugar", to: "c.md", age: 5)
        await store.refresh()
        #expect(try await store.search("lugar", in: nil, limit: 5).isEmpty)
    }

    @Test func aDocumentThatDoesNotOpenIsCountedAndNotTriedEachTime() async throws {
        try folder.write("senha", to: "trancado.pdf", age: 100)
        try folder.write("texto", to: "a.md", age: 100)
        let store = store()
        try await store.add(folder.url, projectID: nil)
        for _ in 0..<2 { await store.refresh() }
        let read = try await source(store)
        #expect(read.state == .ready && read.fileCount == 1 && read.skippedCount == 1)
        #expect(reader.reads.withLock { $0 }.filter { $0 == "trancado.pdf" }.count == 1)
        // Unless the person asks.
        try folder.write("texto", to: "trancado.pdf", age: 100)
        try await store.readAgain(id: read.id)
        await store.refresh()
        #expect(try await source(store).fileCount == 2)
        #expect(try await source(store).skippedCount == 0)
    }

    @Test func aFileSaysWhyItCannotBeRead() async throws {
        for (name, text) in [("trancado.pdf", "senha"), ("vazio.md", "")] { try folder.write(text, to: name) }
        let store = store()
        try await store.add(folder.url.appending(path: "trancado.pdf"), projectID: nil)
        await store.refresh()
        #expect(try await source(store).state == .failed(.locked))
        try await store.add(folder.url.appending(path: "vazio.md"), projectID: nil)
        await store.refresh()
        #expect(try await source(store).state == .failed(.empty))
        try folder.write("x", to: "programa.exe")
        await #expect(throws: KnowledgeSource.Problem.unsupported) { try await store.add(folder.url.appending(path: "programa.exe"), projectID: nil) }
        await #expect(throws: KnowledgeSource.Problem.missing) { try await store.add(folder.url.appending(path: "nada.md"), projectID: nil) }
        #expect(try await store.sources(in: nil).count == 2)
    }

    @Test func aFolderThatIsGoneIsSaidAndWhatWasReadStays() async throws {
        let place = folder.url.appending(path: "Contratos"), away = folder.url.appending(path: "Outro lugar")
        try folder.write("O contrato vence em março.", to: "Contratos/a.md", age: 100)
        let clock = MutexBox(Date.day(0)), store = store { clock.withLock { $0 } }
        try await store.add(place, projectID: nil)
        await store.refresh()
        try FileManager.default.moveItem(at: place, to: away)
        await store.refresh()
        #expect(try await source(store).state == .failed(.missing))
        #expect(try await store.search("contrato", in: nil, limit: 5).count == 1)
        try FileManager.default.moveItem(at: away, to: place)
        await store.refresh()
        #expect(try await source(store).state == .ready)
    }

    @Test func theSamePlaceIsNotThereTwice() async throws {
        try folder.write("texto", to: "a.md", age: 100)
        let store = store()
        for _ in 0..<2 {
            try await store.add(folder.url, projectID: nil)
            await store.refresh()
        }
        #expect(try await store.sources(in: nil).count == 1)
        #expect(try await store.search("texto", in: nil, limit: 5).count == 1)
    }

    @Test func aSourceRemovedWhileItIsReadDoesNotComeBack() async throws {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let slow = TextReader(gate: gate), store = store(reader: slow)
        try folder.write("texto", to: "a.md")
        try await store.add(folder.url, projectID: nil)
        try await store.delete(id: try await source(store).id)
        open.finish()
        await store.refresh()
        #expect(try await store.sources(in: nil).isEmpty)
        #expect(try await store.search("texto", in: nil, limit: 5).isEmpty)
        #expect(try await database.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM passage") } == 0)
    }

    @Test func aTextIsKeptAsItWasWrittenAndReplaced() async throws {
        let store = store(), id = UUID(), text = "  Linha um\n\n\n\tLinha dois  "
        try await store.save(text: text, titled: "", id: id, projectID: nil)
        #expect(try await store.text(of: id) == text)
        #expect(try await source(store).title == "Linha um")
        try await store.save(text: "Outra coisa", titled: "Título", id: id, projectID: nil)
        #expect(try await store.sources(in: nil).map(\.title) == ["Título"])
        #expect(try await store.search("linha", in: nil, limit: 5).isEmpty)
        #expect(try await store.search("outra", in: nil, limit: 5).count == 1)
        await store.refresh()
        #expect(try await source(store).state == .ready)
    }

    @Test func aFileThatNeverAnswersDoesNotHoldTheOthers() async throws {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        defer { open.finish() }
        var limits = KnowledgeLimits()
        limits.timePerFile = .milliseconds(20)
        try folder.write("texto", to: "a.md")
        let store = store(limits, reader: TextReader(gate: gate))
        try await store.add(folder.url.appending(path: "a.md"), projectID: nil)
        await store.refresh()
        #expect(try await source(store).state == .failed(.notResponding))
    }
}

struct PassageSplitterTests {
    @Test func eachHeadingBeginsAPassage() {
        let passages = PassageSplitter.passages(of: "Antes\n# Um\nTexto um\n\n## Dois ##\n\nTexto dois\n#semespaço\n")
        #expect(passages == [
            .init(heading: nil, text: "Antes"), .init(heading: "Um", text: "Texto um"), .init(heading: "Dois", text: "Texto dois\n#semespaço"),
        ])
    }

    @Test func aCommentInACodeBlockIsNotAHeading() {
        let passages = PassageSplitter.passages(of: "# Um\n```\n# comentário\n\nls\n```\nfim")
        #expect(passages.map(\.heading) == ["Um"])
        #expect(passages.first?.text.contains("# comentário\n\nls") == true)
    }

    @Test func paragraphsStayWholeAndNothingIsLost() {
        let paragraphs = (0..<40).map { "Parágrafo \($0). " + String(repeating: "palavra ", count: 30).trimmingCharacters(in: .whitespaces) }
        let passages = PassageSplitter.passages(of: paragraphs.joined(separator: "\n\n"))
        #expect(passages.count > 5 && passages.allSatisfy { $0.text.count <= PassageSplitter.maximumLength })
        #expect(passages.flatMap { $0.text.components(separatedBy: "\n\n") } == paragraphs)
    }

    @Test func aVeryLongParagraphIsCutAtTheEndOfASentence() {
        let sentence = "Esta frase tem um tamanho comum e termina aqui."
        let passages = PassageSplitter.passages(of: Array(repeating: sentence, count: 100).joined(separator: " "))
        #expect(passages.count > 2 && passages.allSatisfy { $0.text.count <= PassageSplitter.maximumLength && $0.text.hasSuffix("aqui.") })
        #expect(passages.map(\.text).joined(separator: " ").components(separatedBy: sentence).count == 101)
        // Without a single space there is still an end.
        #expect(PassageSplitter.passages(of: String(repeating: "x", count: 5_000)).map(\.text.count) == [1_400, 1_400, 1_400, 800])
    }

    @Test func nothingHasNoPassages() { #expect(PassageSplitter.passages(of: " \n\n# Só um título\n").isEmpty) }
}
