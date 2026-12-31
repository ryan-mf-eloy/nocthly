import Foundation
import NocthlyCore
import Testing
@testable import NocthlyStore

/// The words and the memories the assistant knows the person by.
struct PersonalStoreTests {
    let database: NocthlyDatabase
    let glossary: GlossaryStore
    let memories: MemoryStore
    let projects: ProjectStore
    let launch = Project(name: "Lançamento", symbol: "airplane", colorHex: "#7C7CFF")

    init() async throws {
        database = try .inMemory()
        glossary = GlossaryStore(database: database)
        memories = MemoryStore(database: database)
        projects = ProjectStore(database: database)
        try await projects.save(launch)
    }

    @Test func aTermComesBackAsItWasSavedAndChangesInPlace() async throws {
        var term = GlossaryTerm(term: "OKR", meaning: "Metas do trimestre", sounds: ["oquei erre", "o k r"], projectID: launch.id)
        try await glossary.save(term)
        #expect(try await glossary.terms(in: nil) == [term])
        term.sounds = []
        term.projectID = nil
        try await glossary.save(term)
        #expect(try await glossary.terms(in: nil) == [term])
        try await glossary.delete(id: term.id)
        #expect(try await glossary.terms(in: nil).isEmpty)
    }

    @Test func aProjectHasItsOwnAndThoseOfEverywhere() async throws {
        let other = Project(name: "Outro", symbol: "folder", colorHex: "#FFFFFF")
        try await projects.save(other)
        for (name, project) in [("Zeta", nil), ("ágil", launch.id), ("Beta", other.id)] as [(String, UUID?)] {
            try await glossary.save(GlossaryTerm(term: name, projectID: project))
            try await memories.save(Memory(text: name, projectID: project))
        }
        #expect(try await glossary.terms(in: launch.id).map(\.term) == ["ágil", "Zeta"])
        #expect(try await glossary.terms(in: nil).map(\.term) == ["ágil", "Beta", "Zeta"])
        #expect(Set(try await memories.memories(in: launch.id).map(\.text)) == ["ágil", "Zeta"])
    }

    @Test func theLastMemoryToChangeComesFirst() async throws {
        let old = Memory(text: "Prefere reuniões de manhã", createdAt: .day(0), updatedAt: .day(0)), new = Memory(text: "Mora em Recife", createdAt: .day(1), updatedAt: .day(1))
        for memory in [new, old] { try await memories.save(memory) }
        #expect(try await memories.memories(in: nil) == [new, old])
        var edited = old
        (edited.text, edited.updatedAt) = ("Prefere reuniões à tarde", .day(2))
        try await memories.save(edited)
        #expect(try await memories.memories(in: nil) == [edited, new])
        try await memories.deleteAll()
        #expect(try await memories.memories(in: nil).isEmpty)
    }

    /// A conversation that is only on screen, or was deleted, does not keep what was said in it from being remembered.
    @Test func aMemoryOutlivesItsConversation() async throws {
        let conversations = ConversationStore(database: database), talk = Conversation(title: "Oi")
        try await conversations.save(talk)
        try await memories.save(Memory(text: "Um", conversationID: talk.id))
        try await memories.save(Memory(text: "Dois", conversationID: UUID()))
        #expect(try await memories.memories(in: nil).compactMap(\.conversationID) == [talk.id])
        try await conversations.delete(id: talk.id)
        #expect(try await memories.memories(in: nil).count == 2)
        #expect(try await memories.memories(in: nil).compactMap(\.conversationID).isEmpty)
    }

    @Test func whatIsKnownOfAProjectLeavesWithItAndNeverBecomesOfEverywhere() async throws {
        let knowledge = KnowledgeStore(database: database, files: nil)
        try await glossary.save(GlossaryTerm(term: "NOC", projectID: launch.id))
        try await memories.save(Memory(text: "O prazo é março", projectID: launch.id))
        try await knowledge.save(text: "Azul petróleo", titled: "Marca", id: nil, projectID: launch.id)
        try await memories.save(Memory(text: "Mora em Recife"))
        let changes = [glossary.changes(), memories.changes(), knowledge.changes()]
        try await projects.delete(id: launch.id)
        for change in changes { #expect(await receivesChange(change)) }
        #expect(try await glossary.terms(in: nil).isEmpty)
        #expect(try await memories.memories(in: nil).map(\.text) == ["Mora em Recife"])
        #expect(try await knowledge.sources(in: nil).isEmpty)
        #expect(try await knowledge.search("petróleo", in: nil, limit: 5).isEmpty)
        // What was still being saved when the project went away.
        await #expect(throws: StoreError.projectNotFound) { try await memories.save(Memory(text: "Tarde", projectID: launch.id)) }
        await #expect(throws: StoreError.projectNotFound) { try await glossary.save(GlossaryTerm(term: "Tarde", projectID: launch.id)) }
        await #expect(throws: StoreError.projectNotFound) { try await knowledge.save(text: "Tarde", titled: "", id: nil, projectID: launch.id) }
    }

    @Test func whatWasDeletedIsNotInTheFile() async throws {
        let app = try TemporaryFolder(), database = try NocthlyDatabase(folder: app.url)
        let term = GlossaryTerm(term: "Zirconia", meaning: "hexafluor"), memory = Memory(text: "Wolframite"), id = UUID()
        let glossary = GlossaryStore(database: database), memories = MemoryStore(database: database), knowledge = KnowledgeStore(database: database, files: nil)
        try await glossary.save(term)
        try await memories.save(memory)
        try await knowledge.save(text: "Quetzalcoatl molybdenum", titled: "Praseodymium", id: id, projectID: nil)
        func stored(_ word: String) throws -> Bool {
            try ["", "-wal"].contains { end in
                let file = app.url.appending(path: NocthlyDatabase.fileName + end)
                return FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file).range(of: Data(word.utf8)) != nil : false
            }
        }
        // The index leaves out what two words have in common, so an end is looked for.
        let words = ["irconia", "exafluor", "olframite", "uetzalcoatl", "olybdenum", "aseodymium"]
        for word in words { #expect(try stored(word), "\(word)") }
        try await glossary.delete(id: term.id)
        try await memories.delete(id: memory.id)
        try await knowledge.delete(id: id)
        for word in words { #expect(try !stored(word), "\(word)") }
    }
}
