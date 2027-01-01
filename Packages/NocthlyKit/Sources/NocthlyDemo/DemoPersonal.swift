import Foundation
import NocthlyCore

// What the assistant knows about the person, for the demo and the tests.

extension DemoData {
    public static var terms: [GlossaryTerm] {
        [
            GlossaryTerm(id: id(80), term: "Aurora", meaning: L("Nosso primeiro cliente", "Our first customer"), projectID: clientProjectID, createdAt: now),
            GlossaryTerm(
                id: id(81), term: "Nocthly", meaning: L("O app que vive no notch", "The app that lives in the notch"),
                sounds: ["noctly", L("nóquili", "nockly")], createdAt: now
            ),
            GlossaryTerm(
                id: id(82), term: "OKR", meaning: L("As metas de cada trimestre", "The goals of each quarter"),
                sounds: [L("oquei erre", "okay are")], createdAt: now
            ),
            GlossaryTerm(id: id(83), term: L("Sexta sem reunião", "No-meeting Friday"), createdAt: now),
        ]
    }

    public static var memories: [Memory] {
        func memory(_ number: Int, _ text: String, in project: UUID? = nil, age: TimeInterval) -> Memory {
            let date = now.addingTimeInterval(-age)
            return Memory(id: id(number), text: text, projectID: project, conversationID: conversationID, createdAt: date, updatedAt: date)
        }
        return [
            memory(84, L("Prefere reuniões de manhã e deixa as sextas livres", "Prefers meetings in the morning and keeps Fridays free"), age: 3_600),
            memory(85, L("A Marina revisa todo texto que sai", "Marina reviews every text that goes out"), in: launchProjectID, age: 86_400),
            memory(86, L("Quer ver os números antes da explicação", "Wants to see the numbers before the explanation"), age: 345_600),
        ]
    }

    public static var knowledge: [KnowledgeSource] {
        let documents = URL(filePath: "/Users/ana/Documents")
        func source(
            _ number: Int, _ kind: KnowledgeSource.Kind, _ title: String, in project: UUID? = nil, state: KnowledgeSource.State = .ready, files: Int = 1,
            skipped: Int = 0, age: TimeInterval
        ) -> KnowledgeSource {
            let date = now.addingTimeInterval(-age)
            return KnowledgeSource(
                id: id(number), kind: kind, title: title, url: kind == .text ? nil : documents.appending(path: title), projectID: project, state: state,
                fileCount: files, skippedCount: skipped, createdAt: date, updatedAt: date
            )
        }
        return [
            source(90, .folder, L("Pesquisa com clientes", "Customer research"), state: .reading(done: 12, total: 40), files: 12, age: 60),
            source(91, .folder, L("Produto", "Product"), in: launchProjectID, files: 128, skipped: 3, age: 86_400),
            source(92, .file, L("Guia de marca.pdf", "Brand guide.pdf"), age: 172_800),
            source(93, .text, L("Como a gente escreve", "How we write"), age: 259_200),
        ]
    }
}

public final class DemoGlossary: GlossaryRepository {
    private let items: MutexBox<[GlossaryTerm]>
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ terms: [GlossaryTerm]) { items = MutexBox(terms) }
    public func terms(in projectID: UUID?) -> [GlossaryTerm] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }
            .sorted { $0.term.localizedStandardCompare($1.term) == .orderedAscending }
    }
    public func save(_ term: GlossaryTerm) {
        items.withLock { list in
            if let index = list.firstIndex(where: { $0.id == term.id }) { list[index] = term } else { list.append(term) }
        }
        broadcaster.send(())
    }
    public func delete(id: UUID) { items.withLock { $0.removeAll { $0.id == id } }; broadcaster.send(()) }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

public final class DemoMemories: MemoryRepository {
    private let items: MutexBox<[Memory]>
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ memories: [Memory]) { items = MutexBox(memories) }
    public func memories(in projectID: UUID?) -> [Memory] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }.sorted { $0.updatedAt > $1.updatedAt }
    }
    public func save(_ memory: Memory) {
        items.withLock { list in
            if let index = list.firstIndex(where: { $0.id == memory.id }) { list[index] = memory } else { list.append(memory) }
        }
        broadcaster.send(())
    }
    public func delete(id: UUID) { items.withLock { $0.removeAll { $0.id == id } }; broadcaster.send(()) }
    public func deleteAll() { items.withLock { $0 = [] }; broadcaster.send(()) }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

/// Takes what is given to it and reads nothing.
public final class DemoKnowledge: KnowledgeService {
    private let items: MutexBox<[KnowledgeSource]>
    private let texts = MutexBox<[UUID: String]>([:])
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ sources: [KnowledgeSource]) { items = MutexBox(sources) }
    public func sources(in projectID: UUID?) -> [KnowledgeSource] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }
    }
    public func add(_ url: URL, projectID: UUID?) {
        items.withLock { list in
            guard !list.contains(where: { $0.url == url && $0.projectID == projectID }) else { return }
            list.insert(KnowledgeSource(kind: url.hasDirectoryPath ? .folder : .file, title: url.lastPathComponent, url: url, projectID: projectID), at: 0)
        }
        broadcaster.send(())
    }
    public func save(text: String, titled title: String, id: UUID?, projectID: UUID?) {
        let source = KnowledgeSource(
            id: id ?? UUID(), kind: .text, title: title.isEmpty ? String(text.prefix(40)) : title, projectID: projectID, state: .ready, fileCount: 1
        )
        texts.withLock { $0[source.id] = text }
        items.withLock { list in
            if let index = list.firstIndex(where: { $0.id == source.id }) { list[index] = source } else { list.insert(source, at: 0) }
        }
        broadcaster.send(())
    }
    public func text(of id: UUID) -> String? {
        texts.withLock { $0[id] } ?? (items.withLock { $0.contains { $0.id == id && $0.kind == .text } }
            ? L("Frases curtas. Sem jargão com cliente. Um pedido por mensagem.", "Short sentences. No jargon with customers. One request per message.") : nil)
    }
    public func delete(id: UUID) { items.withLock { $0.removeAll { $0.id == id } }; broadcaster.send(()) }
    public func refresh() {}
    public func readAgain(id: UUID) {}
    public func search(_ query: String, in projectID: UUID?, limit: Int) -> [KnowledgePassage] {
        Array(sources(in: projectID).filter { $0.title.localizedCaseInsensitiveContains(query) }.prefix(limit)).map {
            KnowledgePassage(sourceID: $0.id, sourceTitle: $0.title, text: $0.title)
        }
    }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

extension DemoData {
    public static var skills: [Skill] {
        func skill(_ name: String, _ title: String?, _ about: String, _ place: Skill.Place = .own, isOn: Bool = true) -> Skill {
            let root = place == .own ? "/Users/ana/Library/Application Support/Nocthly/Skills" : "/Users/ana/.\(place.rawValue)/skills"
            return Skill(name: name, title: title, about: about, folder: URL(filePath: root).appending(path: name), place: place, isOn: isOn)
        }
        return [
            skill("status-report", L("Relatório de status", "Status report"), L("Para contar à diretoria como vai um projeto.", "For telling the board how a project is going.")),
            skill("customer-reply", L("Resposta a cliente", "Customer reply"), L("Quando um cliente reclama ou pede um prazo.", "When a customer complains or asks for a date.")),
            skill("meeting-minutes", nil, L("Transforma uma reunião em ata, com donos e datas.", "Turns a meeting into minutes, with owners and dates."), .agents),
            skill("frontend-design", nil, L("Desenha telas e componentes.", "Designs screens and components."), .claude, isOn: false),
        ]
    }
}

public final class DemoSkills: SkillsService {
    private let items: MutexBox<[Skill]>
    private let texts = MutexBox<[Skill.ID: String]>([:])
    private let broadcaster = ChangeBroadcaster<Void>()
    public init(_ skills: [Skill]) { items = MutexBox(skills) }
    public func skills() -> [Skill] { items.withLock { $0 } }
    public func text(of skill: Skill) -> SkillText {
        SkillText(title: skill.displayName, about: skill.about, instructions: texts.withLock { $0[skill.id] } ?? L(
            "1. Comece pelo que mudou desde o último.\n2. Diga o risco maior e quem cuida dele.\n3. Termine com o próximo passo e a data.",
            "1. Start with what changed since the last one.\n2. Say the biggest risk and who is on it.\n3. End with the next step and its date."
        ))
    }
    public func file(_ path: String, of skill: Skill) throws -> String { throw SkillProblem.missing }
    public func add(_ url: URL) -> [Skill] {
        let skill = Skill(name: Skill.name(from: url.deletingPathExtension().lastPathComponent), about: url.lastPathComponent, folder: url)
        put(skill)
        return [skill]
    }
    public func save(_ text: SkillText, replacing skill: Skill?) -> Skill {
        let name = Skill.name(from: text.title)
        var new = skill ?? Skill(name: name, about: text.about, folder: URL(filePath: "/Users/ana/Library/Application Support/Nocthly/Skills").appending(path: name))
        (new.title, new.about) = (text.title, text.about)
        texts.withLock { [new] in $0[new.id] = text.instructions }
        put(new)
        return new
    }
    public func delete(_ skill: Skill) { items.withLock { $0.removeAll { $0.id == skill.id } }; broadcaster.send(()) }
    public func changes() -> AsyncStream<Void> { broadcaster.stream() }
    private func put(_ skill: Skill) {
        items.withLock { list in
            if let index = list.firstIndex(where: { $0.id == skill.id }) { list[index] = skill } else { list.insert(skill, at: 0) }
        }
        broadcaster.send(())
    }
}
