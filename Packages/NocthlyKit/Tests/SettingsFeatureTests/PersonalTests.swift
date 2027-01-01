import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
import Testing
@testable import SettingsFeature

@Suite("A term in one line")
struct GlossaryLineTests {
    @Test(arguments: [
        ("OKR: metas do trimestre", "OKR", "metas do trimestre"), ("  Nocthly =  o app do notch ", "Nocthly", "o app do notch"),
        ("SLA - prazo combinado", "SLA", "prazo combinado"), ("NPS – nota: de 0 a 10", "NPS", "nota: de 0 a 10"), ("Orion", "Orion", ""),
        ("e-mail frio", "e-mail frio", ""), ("CI/CD:", "CI/CD", ""),
    ])
    func readsTheTermAndWhatItMeans(line: String, term: String, meaning: String) throws {
        let read = try #require(GlossaryLine(line))
        #expect(read.term == term && read.meaning == meaning)
    }

    @Test(arguments: ["", "   ", ": sem termo"])
    func nothingWithoutATerm(line: String) { #expect(GlossaryLine(line) == nil) }

    @Test func aPastedPageBecomesAShortLine() throws {
        let read = try #require(GlossaryLine(String(repeating: "a", count: 500) + ":" + String(repeating: "b\n", count: 900)))
        #expect(read.term.count == GlossaryLine.longestTerm && read.meaning.count == GlossaryLine.longestMeaning)
        #expect(!read.meaning.contains("\n"))
    }
}

@MainActor
@Suite("What the assistant knows")
struct PersonalModelTests {
    /// Remembers what was asked, and refuses what it is told to.
    actor FakeKnowledge: KnowledgeService {
        private(set) var items: [KnowledgeSource]
        private(set) var saved: [String] = []
        private(set) var refreshes = 0
        private(set) var again: [UUID] = []
        private let refuses: KnowledgeSource.Problem?
        init(_ items: [KnowledgeSource] = [], refuses: KnowledgeSource.Problem? = nil) {
            self.items = items
            self.refuses = refuses
        }
        func sources(in projectID: UUID?) -> [KnowledgeSource] { items }
        func add(_ url: URL, projectID: UUID?) throws {
            if let refuses { throw refuses }
            if !items.contains(where: { $0.url?.path == url.path && $0.projectID == projectID }) {
                items.append(KnowledgeSource(kind: .file, title: url.lastPathComponent, url: url, projectID: projectID))
            }
        }
        func save(text: String, titled title: String, id: UUID?, projectID: UUID?) {
            saved.append(text)
            items.removeAll { $0.id == id }
            items.append(KnowledgeSource(id: id ?? UUID(), kind: .text, title: title, projectID: projectID, state: .ready))
        }
        func text(of id: UUID) -> String? { saved.last }
        func delete(id: UUID) { items.removeAll { $0.id == id } }
        func refresh() { refreshes += 1 }
        func readAgain(id: UUID) { again.append(id) }
        func search(_ query: String, in projectID: UUID?, limit: Int) -> [KnowledgePassage] { [] }
        nonisolated func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    }

    private struct Refusing: GlossaryRepository {
        struct Full: LocalizedError { var errorDescription: String? { "disk is full" } }
        func terms(in projectID: UUID?) -> [GlossaryTerm] { [] }
        func save(_ term: GlossaryTerm) throws { throw Full() }
        func delete(id: UUID) throws { throw Full() }
        func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    }

    private func personal(_ change: (inout AppServices) -> Void) -> (PersonalModel, SettingsModel) {
        let model = makeModel(change)
        return (model.personal, model)
    }

    // MARK: Glossary

    @Test func aLineAndReturnAddATerm() async {
        let glossary = DemoGlossary([]), project = UUID()
        let (personal, _) = personal { $0.glossary = glossary }
        personal.line = "OKR: metas do trimestre"
        personal.addTerm()
        #expect(personal.line.isEmpty)
        #expect(personal.terms?.map(\.term) == ["OKR"])
        personal.projectID = project
        personal.line = "Aurora"
        personal.addTerm()
        personal.line = "  "
        personal.addTerm()
        await personal.settle()
        #expect(glossary.terms(in: nil).map(\.term) == ["Aurora", "OKR"])
        #expect(glossary.terms(in: nil).map(\.projectID) == [project, nil])
        #expect(personal.terms == glossary.terms(in: nil))
    }

    /// Otherwise the same word would be in the instructions twice.
    @Test func aTermThatIsAlreadyThereGetsTheNewMeaning() async {
        let old = GlossaryTerm(term: "OKR", meaning: "metas", sounds: ["oquei erre"]), glossary = DemoGlossary([old])
        let (personal, _) = personal { $0.glossary = glossary }
        personal.line = "Orion"
        personal.addTerm()
        await personal.settle()
        personal.line = "okr: metas do trimestre"
        personal.addTerm()
        personal.line = "OKR"
        personal.addTerm()
        await personal.settle()
        #expect(glossary.terms(in: nil).map(\.term) == ["OKR", "Orion"])
        #expect(glossary.terms(in: nil).first?.meaning == "metas do trimestre")
        #expect(glossary.terms(in: nil).first?.sounds == ["oquei erre"])
    }

    @Test func whatIsTypedLastIsWhatStays() async {
        let term = GlossaryTerm(term: "OKR"), glossary = DemoGlossary([term])
        let (personal, _) = personal { $0.glossary = glossary }
        personal.line = "Orion"
        personal.addTerm()
        await personal.settle()
        for text in ["m", "me", "met", "metas"] { personal.items[term: term.id].meaning = text }
        #expect(personal.items[term: term.id].meaning == "metas")
        // A term without a name would be nothing at all.
        personal.items[term: term.id].term = "  "
        #expect(personal.items[term: term.id].term == "OKR")
        await personal.settle()
        #expect(glossary.terms(in: nil).first { $0.id == term.id }?.meaning == "metas")
    }

    @Test func aRemovedTermComesBackWithUndoAndNotByItself() async throws {
        let term = GlossaryTerm(term: "OKR"), glossary = DemoGlossary([term, GlossaryTerm(term: "Orion")])
        let (personal, model) = personal { $0.glossary = glossary }
        let following = Task { await personal.followTerms() }
        defer { following.cancel() }
        while personal.terms == nil { await Task.yield() }
        personal.remove(term)
        // A field that was open saves what was in it when it goes.
        personal.items[term: term.id].meaning = "metas"
        await personal.settle()
        #expect(glossary.terms(in: nil).map(\.term) == ["Orion"])
        let undo = try #require(model.toast?.action)
        undo()
        await personal.settle()
        #expect(glossary.terms(in: nil).map(\.term) == ["OKR", "Orion"])
    }

    @Test func aDiskThatRefusesIsSaid() async {
        let (personal, model) = personal { $0.glossary = Refusing() }
        personal.line = "OKR"
        personal.addTerm()
        await personal.settle()
        #expect(model.toast?.message.contains("disk is full") == true)
        // What is on screen is what is kept.
        #expect(personal.terms == [])
    }

    // MARK: Memory

    @Test func aMemoryIsChangedAndForgotten() async throws {
        let memory = Memory(text: "Prefere manhãs", updatedAt: .distantPast), memories = DemoMemories([memory])
        let (personal, model) = personal { $0.memories = memories }
        let following = Task { await personal.followMemories() }
        defer { following.cancel() }
        while personal.memories == nil { await Task.yield() }
        personal.items[memory: memory.id].text = "Prefere tardes"
        personal.items[memory: memory.id].text = " "
        await personal.settle()
        #expect(memories.memories(in: nil).map(\.text) == ["Prefere tardes"])
        #expect(try #require(memories.memories(in: nil).first).updatedAt > .distantPast)
        personal.remove(try #require(personal.memories?.first))
        await personal.settle()
        #expect(memories.memories(in: nil).isEmpty)
        let undo = try #require(model.toast?.action)
        undo()
        await personal.settle()
        #expect(memories.memories(in: nil).map(\.text) == ["Prefere tardes"])
    }

    // MARK: Knowledge

    @Test func whatCannotBeReadIsSaidWithItsName() async {
        let (personal, model) = personal { $0.knowledge = FakeKnowledge(refuses: .unsupported) }
        await personal.add([URL(filePath: "/tmp/foto.heic")])
        #expect(model.toast?.message.contains("foto.heic") == true)
        #expect(model.toast?.message.contains(KnowledgeSource.Problem.unsupported.localizedDescription) == true)
        await personal.add([URL(filePath: "/tmp/a.heic"), URL(filePath: "/tmp/b.heic")])
        #expect(model.toast?.message.hasPrefix("2 ") == true)
    }

    @Test func aSourceThatMovedIsReplacedByTheNewPlace() async {
        let old = KnowledgeSource(kind: .file, title: "guia.pdf", url: URL(filePath: "/tmp/old/guia.pdf"), projectID: UUID(), state: .failed(.missing))
        let knowledge = FakeKnowledge([old])
        let (personal, _) = personal { $0.knowledge = knowledge }
        await personal.replace(old, with: URL(filePath: "/tmp/new/guia.pdf"))
        #expect(await knowledge.items.map(\.url?.path) == ["/tmp/new/guia.pdf"])
        #expect(await knowledge.items.first?.projectID == old.projectID)
    }

    /// Choosing the folder again is how macOS is told that it may be read.
    @Test func theSamePlaceChosenAgainStays() async {
        let old = KnowledgeSource(kind: .folder, title: "docs", url: URL(filePath: "/tmp/docs", directoryHint: .notDirectory), state: .failed(.notAllowed))
        let knowledge = FakeKnowledge([old])
        let (personal, _) = personal { $0.knowledge = knowledge }
        await personal.replace(old, with: URL(filePath: "/tmp/docs", directoryHint: .isDirectory))
        #expect(await knowledge.items.map(\.id) == [old.id])
    }

    @Test func aTextIsKeptAlsoWhenThePanelCloses() async {
        let knowledge = FakeKnowledge(), project = UUID()
        let (personal, _) = personal { $0.knowledge = knowledge }
        personal.projectID = project
        personal.write()
        personal.keepWriting()
        await personal.settle()
        #expect(await knowledge.items.isEmpty)
        personal.write()
        personal.writing?.text = "Frases curtas."
        personal.keepWriting()
        #expect(personal.writing == nil)
        await personal.settle()
        #expect(await knowledge.saved == ["Frases curtas."])
        #expect(await knowledge.items.first?.projectID == project)
    }

    @Test func aTextIsKeptWhenTheAppQuitsInTheMiddleOfIt() async {
        let knowledge = FakeKnowledge()
        let (personal, _) = personal { $0.knowledge = knowledge }
        personal.write()
        personal.writing?.text = "Frases curtas."
        await SettingsActions.finishSaving()
        #expect(await knowledge.saved == ["Frases curtas."])
        #expect(personal.writing == nil)
    }

    /// The assistant's own words are the only thing that is nowhere else.
    @Test func aRemovedTextComesBackWhole() async throws {
        let knowledge = FakeKnowledge()
        let (personal, model) = personal { $0.knowledge = knowledge }
        personal.write()
        personal.writing?.text = "Frases curtas."
        personal.keepWriting()
        await personal.settle()
        let source = try #require(await knowledge.items.first)
        await personal.remove(source)
        await personal.settle()
        #expect(await knowledge.items.isEmpty)
        let undo = try #require(model.toast?.action)
        undo()
        await personal.settle()
        #expect(await knowledge.items.map(\.id) == [source.id])
        #expect(await knowledge.saved == ["Frases curtas.", "Frases curtas."])
    }

    @Test func looksAtTheDiskWhenItIsShown() async {
        let knowledge = FakeKnowledge([KnowledgeSource(kind: .text, title: "a", state: .ready)])
        let (personal, _) = personal { $0.knowledge = knowledge }
        #expect(await knowledge.refreshes == 0)
        await personal.followSources()
        #expect(personal.sources?.count == 1)
        while await knowledge.refreshes == 0 { await Task.yield() }
    }

    // MARK: Skills

    @Test func aSkillThatIsHalfWrittenIsNotKept() async throws {
        let skills = DemoSkills([])
        let (personal, _) = personal { $0.skills = skills }
        personal.writeSkill()
        personal.writingSkill?.text.title = "Ata"
        personal.keepSkill()
        await personal.settle()
        #expect(skills.skills().isEmpty && personal.writingSkill == nil)
        personal.writeSkill()
        personal.writingSkill?.text = SkillText(title: "Ata do cliente", instructions: "Liste os donos.")
        personal.keepSkill()
        await personal.settle()
        // Without saying when, its name is what there is to go by.
        #expect(skills.skills().map(\.about) == ["Ata do cliente"])
        let skill = try #require(skills.skills().first)
        await personal.edit(skill)
        #expect(personal.writingSkill?.text.instructions == "Liste os donos.")
        personal.writingSkill = nil
        await personal.remove(skill)
        await personal.settle()
        #expect(skills.skills().isEmpty)
    }

    // MARK: Around it

    @Test func aPartWithNothingBehindItIsNotThere() {
        #expect(makeModel().personal.parts == [.preferences, .skills, .knowledge, .glossary, .memory])
        #expect(personal { ($0.knowledge, $0.memories, $0.skills) = (nil, nil, nil) }.0.parts == [.preferences, .glossary])
    }

    @Test func searchGoesToThePart() {
        let model = makeModel()
        model.query = "glossary"
        model.openPicked()
        #expect(model.notch.state.route == .settings(.assistant) && model.personal.part == .glossary)
        // Where these used to be is not where they are looked for now.
        for (query, id) in [("instruções", SettingID.instructions), ("apelido", .name), ("nickname", .name), ("tone", .tone)] {
            #expect(SettingsSearch.results(for: query).contains(id))
            model.seek(id)
            #expect(model.notch.state.route == .settings(.assistant) && model.personal.part == .preferences)
        }
        model.seek(.instructions)
        #expect(model.unfolded.contains(.instructions))
    }

    @Test func aFileIsPickedAndAdded() async {
        let knowledge = FakeKnowledge(), system = FakeSystem()
        system.folder = URL(filePath: "/tmp/docs")
        let (_, model) = personal { ($0.knowledge, $0.system) = (knowledge, system) }
        model.pickFolder(for: .knowledge)
        while await knowledge.items.isEmpty { await Task.yield() }
        #expect(await knowledge.items.map(\.title) == ["docs"])
    }
}

@MainActor
@Suite("The words of what the assistant knows")
struct PersonalWordsTests {
    @Test func everyAnswerHasAnExampleOfItsOwn() {
        for language in AppLanguage.allCases {
            let all = inLanguage(language) {
                AppSettings.Assistant.Tone.allCases.flatMap { tone in PersonalWords.lengths.map { PersonalWords.example(tone, $0) } }
            }
            #expect(Set(all).count == AppSettings.Assistant.Tone.allCases.count * 3)
            for start in stride(from: 0, to: all.count, by: 3) {
                #expect(all[start].count < all[start + 1].count && all[start + 1].count < all[start + 2].count)
            }
        }
        #expect(Set(PersonalWords.lengths) == Set(AppSettings.Assistant.Length.allCases))
        #expect(Set(PersonalWords.choices) == Set(AppSettings.Assistant.Memory.allCases))
    }

    @Test func aSourceSaysHowItIsGoing() {
        var folder = KnowledgeSource(kind: .folder, title: "docs", state: .reading(done: 12, total: 40))
        inLanguage(.portuguese) {
            #expect(PersonalWords.status(of: folder) == "Lendo 12 de 40")
            folder.state = .ready
            (folder.fileCount, folder.skippedCount) = (1_128, 3)
            #expect(PersonalWords.status(of: folder) == "1.128 arquivos · 3 de fora")
            (folder.fileCount, folder.skippedCount) = (1, 0)
            #expect(PersonalWords.status(of: folder) == "1 arquivo")
        }
        #expect(PersonalWords.status(of: KnowledgeSource(kind: .file, title: "a.pdf", url: URL(filePath: "/a.pdf"), state: .ready)) == "PDF")
        for problem in KnowledgeSource.Problem.allCases {
            folder.state = .failed(problem)
            #expect(PersonalWords.status(of: folder) == problem.localizedDescription)
            #expect(PersonalWords.isElsewhere(folder) == [.missing, .notAllowed].contains(problem))
        }
    }

    @Test func aLanguageThatIsNotInTheListStaysChosen() {
        #expect(PersonalWords.languages(current: "nl-NL").last?.code == "nl-NL")
        #expect(PersonalWords.languages(current: nil).first?.code == nil)
    }
}
