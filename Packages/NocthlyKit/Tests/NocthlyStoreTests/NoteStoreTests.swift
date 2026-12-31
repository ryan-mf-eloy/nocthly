import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

struct NoteStoreTests {
    let database: NocthlyDatabase
    let store: NoteStore

    init() throws {
        database = try .inMemory()
        store = NoteStore(database: database)
    }

    private static let event = LinkedEvent(id: "e1", title: "Orçamento", start: .day(1), end: .day(1.1), calendarName: "Trabalho", colorHex: "#33B679")

    @Test func aNoteKeepsItsEventUntilItIsChanged() async throws {
        var note = Note(body: "Ideias", event: Self.event)
        try await store.save(note)
        #expect(try await store.note(id: note.id)?.event == Self.event)
        try await store.link(note.id, to: nil)
        // A copy from before the change.
        note.body = "Ideias e dúvidas"
        try await store.save(note)
        let stored = try #require(try await store.note(id: note.id))
        #expect(stored.event == nil && stored.body == "Ideias e dúvidas")
        try await store.link(note.id, to: Self.event)
        #expect(try await store.note(id: note.id)?.event == Self.event)
    }

    @Test func theNoteOfADeletedMeetingKeepsTheEvent() async throws {
        let meetings = MeetingStore(database: database), meeting = Meeting(title: "Orçamento", appName: "Zoom", event: Self.event)
        try await meetings.save(meeting)
        let note = Note(body: "Resumo", meetingID: meeting.id)
        try await store.save(note)
        try await meetings.delete(id: meeting.id)
        let stored = try #require(try await store.note(id: note.id))
        #expect(stored.meetingID == nil && stored.event == Self.event)
    }

    @discardableResult
    private func save(_ bodies: String...) async throws -> [Note] {
        var notes: [Note] = []
        for (index, body) in bodies.enumerated() {
            notes.append(Note(body: body, createdAt: .day(Double(index)), updatedAt: .day(Double(index))))
            try await store.save(notes[index])
        }
        return notes
    }

    private func found(_ query: String, limit: Int = 50) async throws -> [String] {
        try await store.search(query, limit: limit).map(\.note.title)
    }

    // MARK: Saving

    @Test func savesUpdatesAndDeletes() async throws {
        var note = Note(body: "# Plano", isPinned: true, meetingID: UUID())
        try await store.save(note)
        #expect(try await store.note(id: note.id) == note)

        note.body = "# Plano B"
        note.isPinned = false
        note.meetingID = nil
        try await store.save(note)
        #expect(try await store.notes() == [note])

        try await store.delete(id: note.id)
        #expect(try await store.note(id: note.id) == nil)
        #expect(try await store.notes().isEmpty)
        try await store.delete(id: note.id)
    }

    @Test func ordersPinnedFirstThenByEdit() async throws {
        let old = Note(body: "antiga fixada", isPinned: true, updatedAt: .day(1))
        let middle = Note(body: "meio", updatedAt: .day(2)), recent = Note(body: "recente", updatedAt: .day(3))
        for note in [middle, recent, old] { try await store.save(note) }
        #expect(try await store.notes().map(\.id) == [old.id, recent.id, middle.id])
    }

    @Test func tellsListenersOnlyAboutRealChanges() async throws {
        let note = Note(body: "x")
        let first = store.changes()
        try await store.save(note)
        #expect(await receivesChange(first))

        let second = store.changes()
        try await store.delete(id: UUID())
        _ = try await store.notes()
        #expect(await !receivesChange(second))

        // Another repository on the same database is also heard.
        let third = store.changes()
        try await NoteStore(database: database).delete(id: note.id)
        #expect(await receivesChange(third))
    }

    // MARK: Search

    @Test func ignoresAccentsAndCase() async throws {
        try await save("Reunião de ORÇAMENTO", "outra coisa")
        for query in ["reuniao", "REUNIÃO", "orcamento", "orçamento", "Orc\u{0327}amento"] {
            #expect(try await found(query) == ["Reunião de ORÇAMENTO"], "\(query)")
        }
    }

    @Test func matchesBeginningsOfWordsInAnyOrder() async throws {
        try await save("Plano de lançamento do aplicativo", "Plano de férias")
        #expect(try await found("lanc pla") == ["Plano de lançamento do aplicativo"])
        #expect(try await found("plan").count == 2)
        #expect(try await found("mento").isEmpty)
        #expect(try await found("plano inexistente").isEmpty)
    }

    @Test(arguments: [
        "\"", "\"\"", "'", "(", ")", "*", "^", ":", "-", "+", "{}", "\\", "%", "_", ";--", "\0", "  \n\t ", "",
    ])
    func punctuationAloneFindsNothing(query: String) async throws {
        try await save("qualquer nota")
        #expect(try await store.search(query, limit: 10).isEmpty)
    }

    @Test func operatorsAndQuotesAreOrdinaryText() async throws {
        try await save("salt AND pepper", "NEAR the sea", "foo OR bar NOT baz", "ele disse \"oi\" e saiu", "title: primeiro")
        #expect(try await found("AND") == ["salt AND pepper"])
        #expect(try await found("NEAR(sea)").isEmpty)
        #expect(try await found("near sea") == ["NEAR the sea"])
        #expect(try await found("foo OR bar") == ["foo OR bar NOT baz"])
        #expect(try await found("bar NOT") == ["foo OR bar NOT baz"])
        #expect(try await found("\"oi\"") == ["ele disse \"oi\" e saiu"])
        #expect(try await found("disse\"oi") == ["ele disse \"oi\" e saiu"])
        #expect(try await found("\"oi") == ["ele disse \"oi\" e saiu"])
        #expect(try await found("title:primeiro") == ["title: primeiro"])
        #expect(try await found("pep* ^salt") == ["salt AND pepper"])
        #expect(try await found("foo\0bar") == ["foo OR bar NOT baz"])
        #expect(try await found("x'); DROP TABLE note; --").isEmpty)
        #expect(try await store.notes().count == 5)
    }

    @Test func compoundWordsMatchAsWritten() async throws {
        try await save("falar com ana@acme.com", "o acme é da ana, com certeza", "erro em snake_case_name")
        #expect(try await found("ana@acme.com") == ["falar com ana@acme.com"])
        #expect(try await found("snake_case") == ["erro em snake_case_name"])
    }

    @Test func findsEmoji() async throws {
        try await save("Lançamento 🚀 na sexta\nlevar o foguete 🚀 e a *bandeira*", "Lançamento sem foguete", "Família 👨‍👩‍👧 e ❤️")
        #expect(try await found("🚀") == ["Lançamento 🚀 na sexta"])
        #expect(try await found("lanç 🚀") == ["Lançamento 🚀 na sexta"])
        #expect(try await found("lançamento🚀") == ["Lançamento 🚀 na sexta"])
        #expect(try await found("👨‍👩‍👧") == ["Família 👨‍👩‍👧 e ❤️"])
        #expect(try await found("❤") == ["Família 👨‍👩‍👧 e ❤️"])
        #expect(try await found("🦄").isEmpty)
        let hit = try #require(try await store.search("🚀", limit: 1).first)
        #expect(hit.snippet == "levar o foguete 🚀 e a bandeira")
    }

    @Test func titlesRankAboveBodiesAndTiesByDate() async throws {
        let filler = String(repeating: "\nlinha com outras palavras quaisquer", count: 5)
        try await save("Orçamento" + filler, "Outra coisa\norçamento" + filler, "Mais uma\norçamento" + filler, "Nada" + filler)
        #expect(try await found("orçamento") == ["Orçamento", "Mais uma", "Outra coisa"])
        #expect(try await found("orçamento", limit: 1) == ["Orçamento"])
        #expect(try await found("orçamento", limit: 0).isEmpty)
        #expect(try await found("orçamento", limit: -1).isEmpty)
    }

    @Test func snippetsArePlainTextAroundTheMatch() async throws {
        let filler = String(repeating: "palavra ", count: 40)
        try await save("""
            # Viagem
            - [ ] \(filler)
            Comprar **passagem** para [Lisboa](https://example.com/lisboa) com `desconto`
            """)
        let snippet = try #require(try await store.search("passagem", limit: 1).first?.snippet)
        #expect(snippet.contains("Comprar passagem para Lisboa com desconto"))
        #expect(snippet.hasPrefix("…"))
        #expect(!snippet.contains("\n"))
        // A match in the title shows how the note goes on.
        #expect(try await store.search("viagem", limit: 1).first?.snippet.hasPrefix("palavra palavra") == true)
    }

    @Test func findsLinkAddresses() async throws {
        try await save("Protótipo\nver [aqui](https://figma.com/file/abc)", "Imagem\n![](Attachments/figma.png)")
        #expect(try await found("figma.com") == ["Protótipo"])
        #expect(try await found("figma") == ["Protótipo"])
    }

    @Test func followsEdits() async throws {
        var note = Note(body: "maçã verde")
        try await store.save(note)
        note.body = "banana"
        try await store.save(note)
        #expect(try await found("maçã").isEmpty)
        #expect(try await found("banana") == ["banana"])
        try await store.delete(id: note.id)
        #expect(try await found("banana").isEmpty)
    }

    @Test func searchesFiveThousandNotesInUnderFiftyMilliseconds() async throws {
        let words = "reunião projeto cliente entrega prazo equipe orçamento design código teste versão usuário produto dados".split(separator: " ")
        try await database.write([]) { db in
            for index in 0..<5_000 {
                let text = (0..<150).map { words[(index * 7 + $0 * $0) % words.count] }.joined(separator: " ")
                try Note(body: "# Nota \(index)\n\(text)", updatedAt: .day(Double(index))).save(to: db)
            }
        }
        let clock = ContinuousClock()
        for query in ["reuniao", "orç proj", "nota 4999", "p", "🚀", "inexistente"] {
            var best = Duration.seconds(1)
            // The other tests want the processor too: what counts is how fast it can be.
            for _ in 0..<100 where best >= .milliseconds(50) {
                best = min(best, try await clock.measure { _ = try await store.search(query, limit: 50) })
            }
            #expect(best < .milliseconds(50), "\(query): \(best)")
        }
        #expect(try await found("nota 4999") == ["Nota 4999"])
    }
}
