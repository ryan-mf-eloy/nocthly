import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// What the assistant knows about the person: their words, what it remembers and what it can look things up in. Reads
/// nothing until its part of the settings is on screen.
@Observable
final class PersonalModel {
    nonisolated enum Part: CaseIterable, Sendable { case preferences, skills, knowledge, glossary, memory }

    /// A text of the person that is being written.
    nonisolated struct Writing: Equatable, Sendable {
        /// `nil` for a new one.
        var id: UUID?
        var title = ""
        var text = ""
        var projectID: UUID?

        var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }
    }

    /// A skill that is being written.
    nonisolated struct SkillWriting: Equatable, Sendable {
        /// `nil` for a new one.
        var skill: Skill?
        var text = SkillText()

        /// Without what to do there is no skill, and without words of when, nobody would know to use it.
        var isComplete: Bool {
            !text.instructions.allSatisfy(\.isWhitespace) && !(text.about + text.title).allSatisfy(\.isWhitespace)
        }
    }

    var part = Part.preferences
    /// Where what is added now counts. `nil` is everywhere.
    var projectID: UUID?
    /// `nil` until read.
    private(set) var terms: [GlossaryTerm]?
    private(set) var memories: [Memory]?
    private(set) var sources: [KnowledgeSource]?
    private(set) var skills: [Skill]?
    /// The term or the memory that is being changed.
    var open: UUID?
    /// A term on its way, in one line. See `GlossaryLine`.
    var line = ""
    var writing: Writing?
    var writingSkill: SkillWriting?
    /// The source whose file is somewhere else now, while the person looks for it.
    @ObservationIgnored var replacing: KnowledgeSource?

    /// Shows a message over the settings.
    @ObservationIgnored var say: (NToastItem) -> Void = { _ in }
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var saving: Task<Void, Never>?
    private var pending = 0
    /// The one that last had something to save, for when the app quits.
    private static weak var last: PersonalModel?

    init(services: AppServices) { self.services = services }

    /// What has nothing behind it is not on screen.
    var parts: [Part] {
        Part.allCases.filter { part in
            switch part {
            case .preferences: true
            case .skills: services.skills != nil
            case .knowledge: services.knowledge != nil
            case .glossary: services.glossary != nil
            case .memory: services.memories != nil
            }
        }
    }

    // MARK: - Following

    /// Each one runs while its part is on screen.
    func followTerms() async {
        guard let changes = services.glossary?.changes() else { return }
        await readTerms()
        for await _ in changes { await readTerms() }
    }

    func followMemories() async {
        guard let changes = services.memories?.changes() else { return }
        await readMemories()
        for await _ in changes { await readMemories() }
    }

    func followSources() async {
        guard let knowledge = services.knowledge else { return }
        let changes = knowledge.changes()
        await readSources()
        // It goes on when the settings close: what was added has to be read.
        Task { await knowledge.refresh() }
        for await _ in changes { await readSources() }
    }

    func followSkills() async {
        guard let changes = services.skills?.changes() else { return }
        await readSkills()
        for await _ in changes { await readSkills() }
    }

    private func readSkills() async { take(await services.skills?.skills(), as: \.skills) }
    private func readTerms() async { take(try? await services.glossary?.terms(in: nil), as: \.terms) }
    private func readMemories() async { take(try? await services.memories?.memories(in: nil), as: \.memories) }
    private func readSources() async { take(try? await services.knowledge?.sources(in: nil), as: \.sources) }

    /// What was read while something is being saved is older than what is on screen.
    private func take<Item: Equatable>(_ list: [Item]?, as place: ReferenceWritableKeyPath<PersonalModel, [Item]?>) {
        guard let list, pending == 0, self[keyPath: place] != list else { return }
        self[keyPath: place] = list
    }

    // MARK: - Saving

    /// One after the other, so that the last thing written is the one that stays.
    private func save(_ work: @escaping @Sendable () async throws -> Void) {
        Self.last = self
        pending += 1
        saving = Task { [previous = saving] in
            await previous?.value
            do {
                try await work()
            } catch {
                say(NToastItem(L("Não consegui salvar: \(error.localizedDescription)", "Could not save: \(error.localizedDescription)"), symbol: "exclamationmark.triangle"))
            }
            pending -= 1
            guard pending == 0 else { return }
            if terms != nil { await readTerms() }
            if memories != nil { await readMemories() }
            if sources != nil { await readSources() }
            if skills != nil { await readSkills() }
        }
    }

    /// Everything written so far is saved.
    func settle() async { await saving?.value }

    static func finishSaving() async {
        guard let last else { return }
        last.keepWriting()
        last.keepSkill()
        await last.settle()
    }

    /// The terms and the memories as the fields change them.
    var items: Items {
        get { Items(terms: terms ?? [], memories: memories ?? []) }
        set {
            for term in newValue.terms { changeTerm(term.id) { $0 = term } }
            for memory in newValue.memories { changeMemory(memory.id) { $0 = memory } }
        }
    }

    nonisolated struct Items: Sendable {
        fileprivate var terms: [GlossaryTerm]
        fileprivate var memories: [Memory]

        subscript(term id: UUID) -> GlossaryTerm {
            get { terms.first { $0.id == id } ?? GlossaryTerm(id: id, term: "") }
            set { if let index = terms.firstIndex(where: { $0.id == id }) { terms[index] = newValue } }
        }

        subscript(memory id: UUID) -> Memory {
            get { memories.first { $0.id == id } ?? Memory(id: id, text: "") }
            set { if let index = memories.firstIndex(where: { $0.id == id }) { memories[index] = newValue } }
        }
    }

    // MARK: - Glossary

    /// Takes the line. One that is already there gets the new meaning.
    func addTerm() {
        guard let new = GlossaryLine(line) else { return }
        line = ""
        var term = terms?.first { $0.projectID == projectID && GlossaryLine.isSame($0.term, new.term) } ?? GlossaryTerm(term: new.term, projectID: projectID)
        if !new.meaning.isEmpty { term.meaning = new.meaning }
        put(term)
    }

    /// Nothing happens to one that was removed meanwhile, nor to one that would lose its name.
    func changeTerm(_ id: UUID, _ body: (inout GlossaryTerm) -> Void) {
        guard let old = terms?.first(where: { $0.id == id }) else { return }
        var new = old
        body(&new)
        if new != old, !new.term.allSatisfy(\.isWhitespace) { put(new) }
    }

    private func put(_ term: GlossaryTerm) {
        guard let glossary = services.glossary else { return }
        var list = terms ?? []
        if let index = list.firstIndex(where: { $0.id == term.id }) { list[index] = term } else { list.insert(term, at: 0) }
        terms = list
        save { try await glossary.save(term) }
    }

    func remove(_ term: GlossaryTerm) {
        guard let glossary = services.glossary else { return }
        terms?.removeAll { $0.id == term.id }
        save { try await glossary.delete(id: term.id) }
        say(NToastItem(L("“\(term.term)” removido", "“\(term.term)” removed")) { [weak self] in self?.put(term) })
    }

    // MARK: - Memory

    func changeMemory(_ id: UUID, _ body: (inout Memory) -> Void) {
        guard let old = memories?.first(where: { $0.id == id }) else { return }
        var new = old
        body(&new)
        guard new != old, !new.text.allSatisfy(\.isWhitespace) else { return }
        new.updatedAt = Date()
        put(new)
    }

    private func put(_ memory: Memory) {
        guard let repository = services.memories else { return }
        var list = memories ?? []
        if let index = list.firstIndex(where: { $0.id == memory.id }) { list[index] = memory } else { list.insert(memory, at: 0) }
        memories = list
        save { try await repository.save(memory) }
    }

    func remove(_ memory: Memory) {
        guard let repository = services.memories else { return }
        memories?.removeAll { $0.id == memory.id }
        save { try await repository.delete(id: memory.id) }
        say(NToastItem(L("Esquecido", "Forgotten")) { [weak self] in self?.put(memory) })
    }

    // MARK: - Skills

    func addSkills(_ urls: [URL]) async {
        guard let service = services.skills else { return }
        var added: [Skill] = [], failure: (any Error)?
        for url in urls {
            do { added += try await service.add(url) } catch { failure = error }
        }
        await readSkills()
        if let failure {
            say(NToastItem(failure.localizedDescription, symbol: "exclamationmark.triangle", duration: 8))
        } else if added.count > 1 {
            say(NToastItem(L("\(added.count) skills adicionadas", "\(added.count) skills added"), symbol: "checkmark"))
        }
    }

    func writeSkill() {
        Self.last = self
        writingSkill = SkillWriting()
    }

    func edit(_ skill: Skill) async {
        do {
            guard let text = try await services.skills?.text(of: skill) else { return }
            Self.last = self
            writingSkill = SkillWriting(skill: skill, text: text)
        } catch {
            say(NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle"))
        }
    }

    /// Also what is on screen when the panel closes, when it is already a skill.
    func keepSkill() {
        guard let service = services.skills, let writing = writingSkill else { return }
        writingSkill = nil
        guard writing.isComplete else { return }
        var text = writing.text
        if text.about.allSatisfy(\.isWhitespace) { text.about = text.title }
        if text.title.allSatisfy(\.isWhitespace) { text.title = text.about.split(separator: " ").prefix(4).joined(separator: " ") }
        save { [text] in try await service.save(text, replacing: writing.skill) }
    }

    func remove(_ skill: Skill) async {
        guard let service = services.skills else { return }
        skills?.removeAll { $0.id == skill.id }
        // What comes with it goes too, and only its text could come back.
        let text = try? await service.text(of: skill)
        save { try await service.delete(skill) }
        guard let text, text.files.isEmpty else { return }
        say(NToastItem(L("“\(skill.displayName)” removida", "“\(skill.displayName)” removed")) { [weak self] in
            self?.save { try await service.save(text, replacing: nil) }
        })
    }

    // MARK: - Knowledge

    func add(_ urls: [URL]) async {
        guard let knowledge = services.knowledge else { return }
        var refused: [(name: String, error: any Error)] = []
        for url in urls {
            do { try await knowledge.add(url, projectID: projectID) } catch { refused.append((url.lastPathComponent, error)) }
        }
        await readSources()
        guard let first = refused.first else { return }
        let message = refused.count == 1
            ? L("“\(first.name)” ficou de fora. \(first.error.localizedDescription)", "“\(first.name)” was left out. \(first.error.localizedDescription)")
            : L("\(refused.count) ficaram de fora. \(first.error.localizedDescription)", "\(refused.count) were left out. \(first.error.localizedDescription)")
        say(NToastItem(message, symbol: "exclamationmark.triangle", duration: 8))
    }

    /// The person found where the source is now.
    func replace(_ source: KnowledgeSource, with url: URL) async {
        guard let knowledge = services.knowledge else { return }
        do {
            let before = Set(try await knowledge.sources(in: nil).map(\.id))
            try await knowledge.add(url, projectID: source.projectID)
            // The same place can be chosen again, which is how macOS is told that it may be read. Then this is still the source.
            let path = url.standardizedFileURL.path
            let hasAnother = try await knowledge.sources(in: nil).contains {
                $0.id != source.id && (!before.contains($0.id) || ($0.projectID == source.projectID && $0.url?.standardizedFileURL.path == path))
            }
            if hasAnother { try await knowledge.delete(id: source.id) }
        } catch {
            say(NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle"))
        }
        await readSources()
    }

    func readAgain(_ source: KnowledgeSource) {
        guard let knowledge = services.knowledge else { return }
        save { try await knowledge.readAgain(id: source.id) }
    }

    func remove(_ source: KnowledgeSource) async {
        guard let knowledge = services.knowledge else { return }
        // Only the text of the person cannot be read again from somewhere else.
        let text = source.kind == .text ? try? await knowledge.text(of: source.id) : nil
        sources?.removeAll { $0.id == source.id }
        save { try await knowledge.delete(id: source.id) }
        say(NToastItem(L("“\(source.title)” removido", "“\(source.title)” removed")) { [weak self] in
            self?.save {
                if let text {
                    try await knowledge.save(text: text, titled: source.title, id: source.id, projectID: source.projectID)
                } else if let url = source.url {
                    try await knowledge.add(url, projectID: source.projectID)
                }
            }
        })
    }

    func write() {
        Self.last = self
        writing = Writing(projectID: projectID)
    }

    func edit(_ source: KnowledgeSource) async {
        guard let text = try? await services.knowledge?.text(of: source.id) else { return }
        Self.last = self
        writing = Writing(id: source.id, title: source.title, text: text, projectID: source.projectID)
    }

    /// Also what is on screen when the panel closes: what was pasted is not lost. An empty text changes nothing.
    func keepWriting() {
        guard let knowledge = services.knowledge, let writing else { return }
        self.writing = nil
        guard !writing.isEmpty else { return }
        let title = writing.title.trimmingCharacters(in: .whitespacesAndNewlines)
        save { try await knowledge.save(text: writing.text, titled: title, id: writing.id, projectID: writing.projectID) }
    }
}
