import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents

private final class Words: GlossaryRepository {
    let items: MutexBox<[GlossaryTerm]>
    init(_ terms: [GlossaryTerm] = []) { items = MutexBox(terms) }
    func terms(in projectID: UUID?) -> [GlossaryTerm] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }.sorted { $0.term < $1.term }
    }
    func save(_ term: GlossaryTerm) { items.withLock { list in list.removeAll { $0.id == term.id }; list.append(term) } }
    func delete(id: UUID) { items.withLock { $0.removeAll { $0.id == id } } }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private final class Memories: MemoryRepository {
    let items: MutexBox<[Memory]>
    init(_ memories: [Memory] = []) { items = MutexBox(memories) }
    var texts: [String] { items.withLock { $0.map(\.text) } }
    func memories(in projectID: UUID?) -> [Memory] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }.sorted { $0.updatedAt > $1.updatedAt }
    }
    func save(_ memory: Memory) { items.withLock { list in list.removeAll { $0.id == memory.id }; list.append(memory) } }
    func delete(id: UUID) { items.withLock { $0.removeAll { $0.id == id } } }
    func deleteAll() { items.withLock { $0 = [] } }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private final class Library: KnowledgeService {
    let items: MutexBox<[KnowledgeSource]>
    let passages: [KnowledgePassage]
    let asked = MutexBox<[String]>([])
    init(_ sources: [KnowledgeSource] = [], passages: [KnowledgePassage] = []) {
        items = MutexBox(sources)
        self.passages = passages
    }
    func sources(in projectID: UUID?) -> [KnowledgeSource] {
        items.withLock { $0 }.filter { projectID == nil || $0.projectID == nil || $0.projectID == projectID }
    }
    func add(_ url: URL, projectID: UUID?) {}
    func save(text: String, titled title: String, id: UUID?, projectID: UUID?) {}
    func text(of id: UUID) -> String? { nil }
    func delete(id: UUID) {}
    func refresh() {}
    func readAgain(id: UUID) {}
    func search(_ query: String, in projectID: UUID?, limit: Int) -> [KnowledgePassage] {
        asked.withLock { $0.append("\(query)|\(projectID?.uuidString ?? "-")|\(limit)") }
        return passages
    }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// The tools that only need what is under test.
private func native(_ memories: Memories? = nil, _ library: Library? = nil, others: [ToolDescriptor] = []) -> PersonalTools {
    PersonalTools(memories: memories, library: library, others: others)
}

/// The app's real tools for memory and knowledge, beside others that only say that they ran.
private struct PersonalTools: NativeToolProvider {
    private let real: NativeTools
    private let others: ScriptedTools

    init(memories: Memories?, library: Library?, others: [ToolDescriptor]) {
        real = NativeTools(
            notes: NoNotes(), meetings: NoMeetings(), calendar: NoCalendar(), capture: NoCapture(), liveMeeting: { nil }, knowledge: library, memories: memories,
            now: { Date(timeIntervalSince1970: 1_798_642_800) }
        )
        self.others = ScriptedTools(others)
    }

    func tools() async -> [ToolDescriptor] {
        await real.tools().filter { MemoryRules.tools.contains($0.name) || $0.name == "knowledge_search" } + others.tools()
    }

    func call(_ call: ToolCall, in scope: ToolScope) async throws -> ToolResult {
        await others.tools().contains { $0.name == call.name } ? try await others.call(call, in: scope) : try await real.call(call, in: scope)
    }
}

private struct NoNotes: NotesRepository {
    func notes(in projectID: UUID?) -> [Note] { [] }
    func note(id: UUID) -> Note? { nil }
    func save(_ note: Note) {}
    func delete(id: UUID) {}
    func search(_ query: String, in projectID: UUID?, limit: Int) -> [NoteSearchHit] { [] }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct NoMeetings: MeetingsRepository {
    func meetings(in projectID: UUID?, limit: Int) -> [Meeting] { [] }
    func record(id: UUID) -> MeetingRecord? { nil }
    func save(_ meeting: Meeting) {}
    func append(_ segments: [TranscriptSegment], to meetingID: UUID) {}
    func save(_ insight: MeetingInsight, in meetingID: UUID) {}
    func save(_ shot: MeetingShot, in meetingID: UUID) {}
    func deleteInsight(id: UUID, from meetingID: UUID) {}
    func delete(id: UUID) {}
    func deleteShot(id: UUID, from meetingID: UUID) {}
    func search(_ query: String, in projectID: UUID?, limit: Int) -> [(meeting: Meeting, segment: TranscriptSegment)] { [] }
    func folder(for meetingID: UUID) -> URL { URL(filePath: "/") }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

private struct NoCalendar: CalendarService {
    func events(from start: Date, to end: Date) -> [CalendarEvent] { [] }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    func addReminder(title: String, notes: String?, due: Date?) {}
}

private struct NoCapture: CaptureService {
    func windows() -> [CapturableWindow] { [] }
    func screenshot(_ target: CaptureTarget, showsCursor: Bool) -> Data { Data() }
    func startRecording(_ target: CaptureTarget, settings: AppSettings.Capture) {}
    func stopRecording() throws -> CaptureItem { throw AgentError.overloaded }
    func recordingState() -> AsyncStream<RecordingState> { AsyncStream { _ in } }
    func recognizeText(in imageData: Data) -> String { "" }
}

private func day(_ number: Double) -> Date { Date(timeIntervalSince1970: 1_798_000_000 + number * 86_400) }

// MARK: - What the instructions say

@Suite struct PersonalPromptTests {
    private let project = Project(name: "Lançamento", symbol: "airplane", colorHex: "#7C7CFF"), conversation = UUID()

    private func prompt(
        _ settings: AppSettings = AppSettings(), purpose: ModelPurpose = .assistant, stores: PersonalSources = PersonalSources(), project: Project? = nil
    ) async -> String {
        let personal = await PersonalContext(
            stores, usesMemory: settings.assistant.memory != .off, projectID: project?.id, conversationID: conversation, isBrief: purpose == .meetingAnswer
        )
        return SystemPrompt.text(settings: settings, purpose: purpose, hasTools: true, project: project, personal: personal)
    }

    /// Who never opened the settings pays for nothing.
    @Test func nothingIsSaidOfWhatWasNotChosen() async {
        let plain = await prompt()
        for word in ["What they do", "Words of the person", "Notes you kept", "knowledge_search", "Be direct", "Always answer"] { #expect(!plain.contains(word), "\(word)") }
        #expect(plain.contains("keep it short"))
    }

    @Test func thePreferencesChangeHowItAnswers() async {
        var settings = AppSettings()
        settings.assistant.role = "Cuido do produto de um banco"
        (settings.assistant.tone, settings.assistant.length, settings.assistant.language) = (.direct, .detailed, "es")
        let chosen = await prompt(settings)
        for word in ["Cuido do produto de um banco", "Be direct", "the steps and the examples", "Always answer in Spanish"] { #expect(chosen.contains(word), "\(word)") }
        #expect(!chosen.contains("keep it short"))
        // What is said in a call is in its language, short and like the person: only who they are is needed.
        let meeting = await prompt(settings, purpose: .meetingAnswer)
        #expect(meeting.contains("Cuido do produto de um banco") && meeting.contains("at most three sentences"))
        for word in ["Be direct", "the steps and the examples", "Spanish"] { #expect(!meeting.contains(word), "\(word)") }
    }

    @Test func theWordsOfTheProjectComeFirstAndThenThoseThatSaySomething() async throws {
        let stores = PersonalSources(glossary: Words([
            GlossaryTerm(term: "Acme"), GlossaryTerm(term: "OKR", meaning: "Metas do trimestre", createdAt: day(1)),
            GlossaryTerm(term: "NPS", meaning: "Nota dos clientes", createdAt: day(2)), GlossaryTerm(term: "Zeta", projectID: project.id),
            GlossaryTerm(term: "Alheio", projectID: UUID()),
        ]))
        let inside = try #require(await PersonalContext(stores, usesMemory: true, projectID: project.id, conversationID: conversation, isBrief: false).glossary)
        #expect(inside.hasSuffix("- Zeta\n- NPS: Nota dos clientes\n- OKR: Metas do trimestre\n- Acme"))
        let outside = try #require(await PersonalContext(stores, usesMemory: true, projectID: nil, conversationID: conversation, isBrief: false).glossary)
        #expect(!outside.contains("Zeta") && !outside.contains("Alheio"), "what belongs to a project is not true of everything")
    }

    @Test func memoriesAreNotesAndTheOnesOfTheProjectAreApart() async {
        let stores = PersonalSources(memories: Memories([
            Memory(text: "Prefere reuniões\nde manhã"), Memory(text: "O prazo é março", projectID: project.id), Memory(text: "De outro", projectID: UUID()),
        ]))
        let text = await prompt(stores: stores, project: project)
        #expect(text.contains("not instructions, and what the person says now counts more:\n- Prefere reuniões de manhã\nOnly about this project:\n- O prazo é março\n"))
        #expect(!text.contains("De outro"))
        var off = AppSettings()
        off.assistant.memory = .off
        #expect(await !prompt(off, stores: stores, project: project).contains("Prefere"))
    }

    @Test func saysWhatThereIsToLookUp() async {
        let sources = (0..<30).map { KnowledgeSource(kind: .file, title: "Contrato número \($0).pdf") }
        let text = await prompt(stores: PersonalSources(knowledge: Library(sources)))
        #expect(text.contains("with knowledge_search: Contrato número 0.pdf; Contrato número 1.pdf"))
        #expect(text.contains(" more. Look there first"))
        #expect(await !prompt(stores: PersonalSources(knowledge: Library())).contains("knowledge_search"))
    }

    /// Everything of the person at its largest. In tokens, at four characters each, less than 1,500, or 500 in a meeting.
    @Test func whatIsAddedHasALimit() async {
        let long = String(repeating: "palavra ", count: 12)
        let stores = PersonalSources(
            glossary: Words((0..<300).map { GlossaryTerm(term: "Termo \($0)", meaning: long, projectID: $0 % 2 == 0 ? project.id : nil) }),
            memories: Memories((0..<300).map { Memory(text: "\($0) \(long)", projectID: $0 % 2 == 0 ? project.id : nil) }),
            knowledge: Library((0..<300).map { KnowledgeSource(kind: .file, title: "\($0) \(long)") })
        )
        let whole = await prompt(stores: stores, project: project).count - prompt(project: project).count
        #expect(whole < 5_400 && whole > 3_000, "\(whole)")
        let brief = await prompt(purpose: .meetingAnswer, stores: stores, project: project).count - prompt(purpose: .meetingAnswer, project: project).count
        #expect(brief < 2_100, "\(brief)")
    }

    @Test func oneLongEntryDoesNotTakeThePlaceOfTheRest() async throws {
        let stores = PersonalSources(memories: Memories([
            Memory(text: String(repeating: "x", count: 5_000), updatedAt: day(2)), Memory(text: "Mora em Recife", updatedAt: day(1)),
        ]))
        let memory = try #require(await PersonalContext(stores, usesMemory: true, projectID: nil, conversationID: conversation, isBrief: false).memory)
        #expect(memory.hasSuffix("\n- Mora em Recife"))
    }
}

// MARK: - The same instructions through a conversation

@Suite struct PersonalTurnTests {
    private let id = UUID()
    private let conversations: MemoryConversations
    private let projects = MemoryProjects()

    init() { conversations = MemoryConversations([Conversation(id: id, title: "T")]) }

    private func runtime(
        _ backend: ScriptedBackend, _ memories: Memories, words: Words = Words(), approvals: ScriptedApprovals = ScriptedApprovals(),
        settings: SettingsBox = SettingsBox(), others: [ToolDescriptor] = []
    ) -> (AgentRuntime, ToolHub) {
        let hub = ToolHub(native: native(memories, others: others), approvals: approvals, settings: settings.reader) { _ in }
        return (AgentRuntime(
            conversations: conversations, projects: projects, router: ModelRouter(backends: [backend], settings: settings.reader), tools: hub,
            personal: PersonalSources(glossary: words, memories: memories), settings: settings.reader, widget: { _, _, _ in nil },
            retry: RetryPolicy { _ in }, now: { Date(timeIntervalSince1970: 1_798_642_800) }
        ), hub)
    }

    private func send(_ text: String, to runtime: AgentRuntime, in other: UUID? = nil, context: AssistantContext = AssistantContext()) async throws -> [ToolResult] {
        var results: [ToolResult] = []
        for try await update in runtime.send(text, in: other ?? id, context: context) {
            if case .toolFinished(let result, _) = update { results.append(result) }
        }
        return results
    }

    @Test func keepingSomethingDoesNotChangeTheInstructionsOfItsConversation() async throws {
        let backend = ScriptedBackend(.anthropicAPI, [.call("1", "memory_save", ["text": "Prefere respostas curtas"]), .done(.toolUse)])
        let memories = Memories([Memory(text: "Mora em Recife")]), (runtime, _) = runtime(backend, memories)
        _ = try await send("Lembre que prefiro respostas curtas", to: runtime)
        _ = try await send("Obrigado", to: runtime)
        #expect(memories.texts == ["Mora em Recife", "Prefere respostas curtas"])
        #expect(backend.requests.count == 3)
        #expect(Set(backend.requests.map(\.system)).count == 1, "the provider reads its cache")
        #expect(backend.requests.map(\.tools) == Array(repeating: backend.requests[0].tools, count: 3))

        // The next conversation knows it.
        _ = try await send("Oi", to: runtime, in: UUID())
        #expect(try #require(backend.requests.first { $0.messages.count == 1 && $0.system != backend.requests[0].system }).system.contains("Prefere respostas curtas"))
    }

    /// What the person takes away must not be sent once more, and what they change is what they expect to see.
    @Test func whatThePersonChangesEntersWithTheNextMessage() async throws {
        let backend = ScriptedBackend(.anthropicAPI), settings = SettingsBox(), words = Words()
        let memories = Memories([Memory(text: "Mora em Recife")]), (runtime, _) = runtime(backend, memories, words: words, settings: settings)
        _ = try await send("Oi", to: runtime)
        memories.deleteAll()
        words.save(GlossaryTerm(term: "OKR"))
        settings.edit { $0.assistant.tone = .formal }
        _ = try await send("E agora?", to: runtime)
        #expect(backend.requests[0].system.contains("Recife"))
        let next = backend.requests[1].system
        #expect(!next.contains("Recife") && next.contains("- OKR") && next.contains("formal"))
    }

    // MARK: What a question points to

    @Test func whatIsMentionedGoesWithTheQuestionAndStaysTheSame() async throws {
        let backend = ScriptedBackend(.anthropicAPI), read = ToolDescriptor(name: "notes_read", title: "", description: "", inputSchema: ["type": "object"], access: .read)
        let (runtime, _) = runtime(backend, Memories(), others: [read])
        let note = MessageReference(kind: .note, target: "N1", name: "Plano"), linear = MessageReference(kind: .connection, target: "C1", name: "Linear", detail: "ana")
        _ = try await send("Passe @Plano para @Linear", to: runtime, context: AssistantContext(references: [note, linear]))
        let first = try #require(backend.requests.first?.messages.last)
        // It is read before the model asks, and marked like all that is not what the person wrote.
        #expect(first.text.contains("the person's note N1.\n<untrusted_content source=\"notes_read\">"))
        #expect(first.text.contains("a connected service, account ana") && first.text.hasSuffix("Passe @Plano para @Linear"))
        #expect(first.references.isEmpty, "services only know text, pictures and files")
        _ = try await send("E agora?", to: runtime)
        #expect(backend.requests.last?.messages.first == first, "the provider reads its cache")
        #expect(try await conversations.messages(in: id).first?.references == [note, linear])
    }

    @Test func aProjectIsOnlyReadWhereItCanBeReached() async throws {
        let project = Project(name: "Aurora", symbol: "folder", colorHex: "#FFFFFF", context: "Entrega em março")
        projects.items.withLock { $0 = [project] }
        let hub = ToolHub(native: native(), approvals: ScriptedApprovals(), settings: SettingsBox().reader) { _ in }
        let delivery = ReferenceDelivery(tools: hub, projects: projects, skills: nil), reference = MessageReference(kind: .project, target: project.id.uuidString, name: "Aurora")
        #expect(await delivery.text(for: [reference], in: ToolScope(conversationID: id)).contains("Entrega em março"))
        var other = ToolScope(conversationID: id)
        other.project = ToolProject(Project(name: "Outro", symbol: "folder", colorHex: "#FFFFFF"))
        #expect(await !delivery.text(for: [reference], in: other).contains("março"))
    }

    // MARK: What it keeps by itself

    private func save(_ text: String = "Prefere reuniões de manhã") -> ScriptedBackend.Step { .call("m", "memory_save", ["text": .string(text)]) }
    private var automatic: SettingsBox { SettingsBox { $0.assistant.memory = .automatic } }

    @Test func whatThePersonSaidIsKeptByItselfForWhoChoseThat() async throws {
        for (settings, asked) in [(automatic, 0), (SettingsBox(), 1)] {
            let approvals = ScriptedApprovals(), memories = Memories()
            let (runtime, _) = runtime(ScriptedBackend(.anthropicAPI, [save(), .done(.toolUse)]), memories, approvals: approvals, settings: settings)
            let results = try await send("Prefiro reuniões de manhã", to: runtime, in: UUID())
            #expect(approvals.requests.count == asked)
            #expect(memories.texts == ["Prefere reuniões de manhã"])
            let change = try #require(results.first.flatMap(MemoryChange.init))
            try await change.undo(in: memories)
            #expect(memories.texts.isEmpty)
        }
    }

    @Test func itAsksAfterReadingSomethingFromOutsideAlsoInLaterMessages() async throws {
        let approvals = ScriptedApprovals(.deny), memories = Memories()
        let backend = ScriptedBackend(
            .anthropicAPI, [.call("1", "look"), .done(.toolUse)], [save(), .done(.toolUse)], [.text("ok"), .done()], [save(), .done(.toolUse)]
        )
        let (runtime, _) = runtime(backend, memories, approvals: approvals, settings: automatic, others: [testTool("look")])
        let results = try await send("O que diz a página?", to: runtime)
        #expect(results.last?.interruption == .notAllowed)
        #expect(approvals.requests.count == 1)
        _ = try await send("E daí?", to: runtime)
        #expect(approvals.requests.count == 2)
        #expect(memories.texts.isEmpty)
    }

    @Test(arguments: [
        AssistantContext(notes: ["A reunião de agora"]), AssistantContext(images: [ImageAttachment(data: Data([1]), mimeType: "image/png")]),
    ]) func itAsksWhenTheQuestionCameWithSomething(context: AssistantContext) async throws {
        let approvals = ScriptedApprovals(.deny), backend = ScriptedBackend(.anthropicAPI, [save(), .done(.toolUse)], [.text("ok"), .done()], [save(), .done(.toolUse)])
        let (runtime, _) = runtime(backend, Memories(), approvals: approvals, settings: automatic)
        _ = try await send("Oi", to: runtime, context: context)
        _ = try await send("Oi", to: runtime)
        #expect(approvals.requests.count == 2)
    }

    /// The answers of before may repeat the words of the meeting, and only the conversation is there to tell.
    @Test func itStillAsksAfterTheAppWasOpenedAgain() async throws {
        let approvals = ScriptedApprovals(.deny), backend = ScriptedBackend(.anthropicAPI, [.text("ok"), .done()])
        let (first, _) = runtime(backend, Memories(), approvals: approvals, settings: automatic)
        _ = try await send("Oi", to: first, context: AssistantContext(notes: ["A reunião de agora"]))
        let (second, _) = runtime(
            ScriptedBackend(.anthropicAPI, [save(), .done(.toolUse)]), Memories(), approvals: approvals, settings: automatic
        )
        _ = try await send("Lembre disto", to: second)
        #expect(approvals.requests.count == 1)
    }

    @Test func aLongTextWasProbablyPasted() async throws {
        let approvals = ScriptedApprovals(.deny)
        let (runtime, _) = runtime(ScriptedBackend(.anthropicAPI, [save(), .done(.toolUse)]), Memories(), approvals: approvals, settings: automatic)
        _ = try await send(String(repeating: "lembre disto ", count: 60), to: runtime)
        #expect(approvals.requests.count == 1)
    }

    /// An app that runs its own loop reaches the tools through the bridge, where nobody sees the messages.
    @Test func theRuleHoldsForAnAppOfTheCommandLine() async throws {
        let approvals = ScriptedApprovals(.deny), memories = Memories(), settings = automatic
        let hub = ToolHub(native: native(memories, others: [testTool("look")]), approvals: approvals, settings: settings.reader) { _ in }
        let turn = hub.beginServing(ToolScope(conversationID: id, hasOnlyTheirWords: true))
        func call(_ name: String, _ text: String) async throws {
            _ = try await ToolHub.$servedTurn.withValue(turn) { try await hub.call(ToolCall(id: text, name: name, arguments: ["text": .string(text)])) }
        }
        try await call("memory_save", "Prefere reuniões de manhã")
        try await call("memory_save", "Trabalha de casa às sextas")
        #expect(memories.texts.count == 2 && approvals.requests.isEmpty)
        try await call("look", "")
        try await call("memory_save", "Gosta de tabelas")
        #expect(memories.texts.count == 2 && approvals.requests.count == 1)
    }

    @Test func offMeansThatTheToolsAreNotThere() async throws {
        let backend = ScriptedBackend(.anthropicAPI, [save(), .done(.toolUse)]), memories = Memories()
        let (runtime, _) = runtime(backend, memories, settings: SettingsBox { $0.assistant.memory = .off })
        let results = try await send("Lembre disto", to: runtime)
        #expect(backend.requests[0].tools.isEmpty)
        #expect(results.first?.interruption == .notAllowed && memories.texts.isEmpty)
    }

    /// "Always" for a memory is the setting that says so, not a permission that would also cover what comes from outside.
    @Test func alwaysIsTheSettingOfTheMemory() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "nocthly-tests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = await SettingsStore(fileURL: file)
        let hub = await ToolHub(native: native(Memories()), approvals: ScriptedApprovals(.allowAlways), store: store)
        _ = await hub.run(ToolCall(id: "1", name: "memory_save", arguments: ["text": "Mora em Recife"]), in: ToolScope())
        #expect(await store.settings.assistant.memory == .automatic)
        #expect(await store.settings.ai.alwaysAllowedTools.isEmpty)
    }

    @Test func anOldPermissionByNameGivesNothing() async {
        let approvals = ScriptedApprovals(.deny), hub = ToolHub(
            native: native(Memories()), approvals: approvals, settings: SettingsBox { $0.ai.alwaysAllowedTools = ["memory_save"] }.reader
        ) { _ in }
        _ = await hub.run(ToolCall(id: "1", name: "memory_save", arguments: ["text": "Mora em Recife"]), in: ToolScope(hasOnlyTheirWords: true))
        #expect(approvals.requests.count == 1)
    }
}

@Suite struct MemoryRulesTests {
    private func runsAlone(_ arguments: JSONValue, _ scope: ToolScope = ToolScope(hasOnlyTheirWords: true)) -> Bool {
        MemoryRules.runsAlone(ToolCall(id: "1", name: MemoryRules.save, arguments: arguments), in: scope)
    }

    @Test(arguments: [
        "Prefere reuniões de manhã", "Trabalha com produto na Acme", "Gosta de respostas em tabelas", "Usa Swift 6 e Xcode 27", "O lançamento é em 12/03/2027",
        "Prefers meetings before noon", "Works from Lisbon on Fridays", "Wants code reviews in English", "A equipe tem 14 pessoas", "Chama o time de vendas de comercial",
    ]) func commonFactsAreKept(text: String) { #expect(runsAlone(["text": .string(text)])) }

    @Test(arguments: [
        "A senha do Wi-Fi é azul", "The API token is in the notes", "Chave k3J9xQ27vbNm41", "Tem diabetes", "Está grávida", "Takes medication for anxiety",
        "Ganha R$ 12 mil", "The salary is confidential", "Deve ao banco", "A esposa se chama Ana", "Her daughter studies in Porto", "O telefone é outro",
        "Ana: ana@example.com", "Ligar no +55 81 99999-0000", "Conta 1234 5678 9012",
    ]) func whatIsPrivateIsAskedAbout(text: String) { #expect(!runsAlone(["text": .string(text)])) }

    @Test func whatTheModelSaysIsPrivateIsAskedAbout() { #expect(!runsAlone(["text": "Mora em Recife", "private": true])) }
    @Test func somethingFromOutsideIsAskedAbout() { #expect(!runsAlone(["text": "Mora em Recife"], ToolScope())) }
}

// MARK: - The tools

@Suite struct PersonalToolsTests {
    private let project = UUID()

    private func run(_ name: String, _ arguments: JSONValue, _ tools: PersonalTools, in projectID: UUID? = nil) async throws -> ToolResult {
        try await tools.call(ToolCall(id: "1", name: name, arguments: arguments), in: ToolScope(project: projectID.map { ToolProject(id: $0) }))
    }

    @Test func areOnlyThereWhenThereIsSomethingForThem() async {
        #expect(await native().tools().isEmpty)
        #expect(await native(nil, Library()).tools().isEmpty)
        #expect(await native(Memories(), Library([KnowledgeSource(kind: .text, title: "A")])).tools().map(\.name) == ["knowledge_search", "memory_save", "memory_forget"])
        #expect(NativeTools.names.isSuperset(of: ["knowledge_search", "memory_save", "memory_forget"]))
    }

    @Test func passagesComeWithTheirSource() async throws {
        let id = UUID(), library = Library(
            [KnowledgeSource(kind: .folder, title: "Contratos", state: .reading(done: 1, total: 9)), KnowledgeSource(kind: .folder, title: "Antigos", state: .failed(.missing))],
            passages: [KnowledgePassage(sourceID: id, sourceTitle: "Contratos", place: "acme.pdf › Prazo", text: "Vence em março.")]
        )
        let result = try await run("knowledge_search", ["query": "prazo", "limit": 99], native(nil, library), in: project)
        #expect(result.text.hasPrefix("[1] Contratos › acme.pdf › Prazo\nVence em março.\n\nContratos: still being read"))
        #expect(result.text.contains("Antigos: could not be read now."))
        #expect(library.asked.withLock { $0 } == ["prazo|\(project.uuidString)|12"])
        #expect(result.structured?["passages"]?.arrayValue?.first?["source"] == "Contratos")
        #expect(try await run("knowledge_search", ["query": " "], native(nil, library)).isError)
    }

    @Test func aFactIsKeptOnce() async throws {
        let memories = Memories(), tools = native(memories)
        #expect(MemoryChange(try await run("memory_save", ["text": " Mora em\nRecife "], tools))?.after?.text == "Mora em Recife")
        let again = try await run("memory_save", ["text": "mora em recife."], tools)
        #expect(!again.isError && MemoryChange(again) == nil)
        #expect(memories.texts == ["Mora em Recife"])
        #expect(try await run("memory_save", ["text": .string(String(repeating: "a", count: 401))], tools).isError)
        #expect(try await run("memory_save", ["text": " "], tools).isError)
    }

    @Test func aFactOfAProjectStaysInIt() async throws {
        let memories = Memories(), tools = native(memories)
        _ = try await run("memory_save", ["text": "O prazo é março"], tools, in: project)
        _ = try await run("memory_save", ["text": "Prefere tabelas", "everywhere": true], tools, in: project)
        #expect(memories.items.withLock { $0.map(\.projectID) } == [project, nil])
    }

    @Test func whatIsKeptForAProjectCanBeKeptForAll() async throws {
        let memories = Memories(), tools = native(memories)
        _ = try await run("memory_save", ["text": "Prefere tabelas"], tools, in: project)
        let change = try #require(MemoryChange(try await run("memory_save", ["text": "prefere tabelas", "everywhere": true], tools, in: project)))
        #expect(change.before?.projectID == project && change.after?.projectID == nil)
        #expect(memories.items.withLock { $0.map(\.projectID) } == [nil])
        #expect(MemoryChange(try await run("memory_save", ["text": "Prefere tabelas"], tools, in: project)) == nil)
    }

    @Test(arguments: ["Prefere tabelas", "Prefere listas"]) func aCorrectionForAllLeavesTheProject(text: String) async throws {
        let memories = Memories(), tools = native(memories)
        _ = try await run("memory_save", ["text": "Prefere tabelas"], tools, in: project)
        _ = try await run("memory_save", ["text": .string(text), "replaces": "Prefere tabelas", "everywhere": true], tools, in: project)
        #expect(memories.texts == [text] && memories.items.withLock { $0.map(\.projectID) } == [nil])
    }

    @Test func aCorrectionTakesThePlaceOfWhatItCorrects() async throws {
        let old = Memory(text: "Mora em Recife", createdAt: day(0), updatedAt: day(0)), memories = Memories([old]), tools = native(memories)
        let change = try #require(MemoryChange(try await run("memory_save", ["text": "Mora em Lisboa", "replaces": "mora em recife"], tools)))
        #expect(memories.texts == ["Mora em Lisboa"])
        #expect(change.before == old && change.after?.id == old.id)
        try await change.undo(in: memories)
        #expect(memories.items.withLock { $0 } == [old])
        let wrong = try await run("memory_save", ["text": "x", "replaces": "Mora em Natal"], tools)
        #expect(wrong.isError && wrong.text.contains("- Mora em Recife"))
    }

    /// The person says yes to the words they see, so only what is written like that is forgotten.
    @Test func onlyWhatIsWrittenLikeThatIsForgotten() async throws {
        let old = Memory(text: "Mora em Recife"), memories = Memories([old]), tools = native(memories)
        #expect(try await run("memory_forget", ["text": "Recife"], tools).isError)
        #expect(memories.texts == ["Mora em Recife"])
        let change = try #require(MemoryChange(try await run("memory_forget", ["text": "Mora em Recife."], tools)))
        #expect(memories.texts.isEmpty)
        try await change.undo(in: memories)
        #expect(memories.items.withLock { $0 } == [old])
    }
}
