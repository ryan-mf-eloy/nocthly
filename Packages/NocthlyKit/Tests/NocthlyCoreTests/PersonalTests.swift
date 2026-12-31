import Foundation
import Testing
@testable import NocthlyCore

@Suite("The words a recogniser expects")
struct SpeechVocabularyTests {
    private let project = UUID()

    @Test func thePersonComesFirstAndTheOthersTakeTurns() {
        let terms = [GlossaryTerm(term: "OKR"), GlossaryTerm(term: "Orion", sounds: ["orião"], projectID: project), GlossaryTerm(term: "SLA")]
        #expect(SpeechVocabulary.words(person: ["Ana", "Aninha"], others: ["Marina", "Theo"], terms: terms) == ["Ana", "Aninha", "Marina", "Orion", "Theo", "OKR", "SLA"])
        #expect(SpeechVocabulary.words(person: [], others: ["Marina"], terms: []) == ["Marina"])
    }

    @Test func nothingIsSaidTwiceNorEmpty() {
        let terms = [GlossaryTerm(term: "Órion"), GlossaryTerm(term: "orion"), GlossaryTerm(term: "  ")]
        #expect(SpeechVocabulary.words(person: ["Ana", " ana ", ""], others: ["ORION"], terms: terms) == ["Ana", "ORION"])
    }

    /// More than this and the recognisers begin to ignore the rest, but both kinds still have to be in it.
    @Test func thereIsALimitAndNobodyIsLeftOut() {
        let words = SpeechVocabulary.words(person: ["Ana"], others: (0..<200).map { "Pessoa \($0)" }, terms: (0..<200).map { GlossaryTerm(term: "Termo \($0)") })
        #expect(words.count == SpeechVocabulary.limit)
        #expect(words.contains("Pessoa 40") && words.contains("Termo 40"))
    }
}

@Suite("What the assistant did to a memory")
struct MemoryChangeTests {
    private actor Shelf: MemoryRepository {
        private(set) var items: [Memory]
        init(_ items: [Memory]) { self.items = items }
        func memories(in projectID: UUID?) -> [Memory] { items }
        func save(_ memory: Memory) {
            items.removeAll { $0.id == memory.id }
            items.append(memory)
        }
        func delete(id: UUID) { items.removeAll { $0.id == id } }
        func deleteAll() { items = [] }
        nonisolated func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    }

    private let old = Memory(text: "Prefere manhãs")
    private var new: Memory {
        var new = old
        new.text = "Prefere tardes"
        return new
    }

    @Test func goesInTheResultAndComesBack() {
        for change in [MemoryChange(after: new), MemoryChange(before: old, after: new), MemoryChange(before: old)] {
            let read = MemoryChange(ToolResult(callID: "1", content: [], structured: change.structured))
            #expect(read?.before?.text == change.before?.text && read?.after?.text == change.after?.text)
            #expect((read?.after ?? read?.before)?.id == old.id)
        }
        #expect(MemoryChange(.text("ok", callID: "1")) == nil)
        #expect(MemoryChange(ToolResult(callID: "1", content: [], structured: MemoryChange(before: old).structured, isError: true)) == nil)
    }

    @Test func undoLeavesThingsAsTheyWere() async throws {
        for (change, before, after) in [(MemoryChange(after: new), [], [new]), (MemoryChange(before: old, after: new), [old], [new]), (MemoryChange(before: old), [old], [])] {
            let shelf = Shelf(after)
            #expect(await change.state(among: shelf.items) == .stands)
            try await change.undo(in: shelf)
            #expect(await shelf.items == before)
            #expect(await change.state(among: shelf.items) == .undone)
        }
    }

    /// What the person wrote since is worth more than what the assistant did.
    @Test func aChangeByHandIsNotTakenBack() {
        var mine = old
        mine.text = "Prefere manhãs de terça"
        #expect(MemoryChange(before: old, after: new).state(among: [mine]) == .changed)
        #expect(MemoryChange(after: new).state(among: [mine]) == .changed)
    }
}
