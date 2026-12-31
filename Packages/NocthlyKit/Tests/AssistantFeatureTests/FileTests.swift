import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import AssistantFeature

/// Files by their names. One called "slow" waits until the test lets it go, and "locked" cannot be read.
private final class NamedFiles: FileReading {
    private let isOpen = MutexBox(false), asked = MutexBox<[String]>([])
    var read: [String] { asked.withLock { $0 } }
    func open() { isOpen.withLock { $0 = true } }

    func describe(_ url: URL) async throws -> FileAttachment {
        if url.lastPathComponent.contains("slow") { while !isOpen.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) } }
        guard url.pathExtension != "" else { throw FileReadingError.folder }
        let isPDF = url.pathExtension == "pdf"
        return FileAttachment(name: url.lastPathComponent, kind: .document, mimeType: isPDF ? "application/pdf" : "application/x", byteCount: 1000, pageCount: 2)
    }

    func read(_ url: URL) async throws -> FileContent {
        asked.withLock { $0.append(url.lastPathComponent) }
        guard !url.lastPathComponent.contains("locked") else { throw FileReadingError.locked }
        return FileContent(text: String(repeating: "a", count: url.lastPathComponent.contains("long") ? 300_000 : 10))
    }
}

@MainActor
struct FileTests {
    private let assistant: ScriptedAssistant
    private let repository = DemoConversations(isEmpty: true)
    private let files = NamedFiles(), stored = StoredFiles(), system = PickerSystem()
    private let settings = SettingsStore(fileURL: nil)
    private let session: AssistantSession

    /// What was copied into the app's folder and what was taken out.
    private final class StoredFiles: AttachmentsRepository {
        let urls = MutexBox<[UUID: URL]>([:])
        let contents = MutexBox<[UUID: FileContent]>([:])
        func add(_ file: FileAttachment, from url: URL) { urls.withLock { $0[file.id] = url } }
        func url(for id: UUID) -> URL? { urls.withLock { $0[id] } }
        func content(of id: UUID) -> FileContent? { contents.withLock { $0[id] } }
        func save(_ content: FileContent, of id: UUID) { contents.withLock { $0[id] = content } }
        func delete(id: UUID) { urls.withLock { $0[id] = nil } }
    }

    init() {
        assistant = ScriptedAssistant(repository)
        var services = AppServices.demo(isEmpty: true)
        services.assistant = assistant
        services.conversations = repository
        services.files = files
        services.attachments = stored
        services.system = system
        settings.settings.ai.models[.assistant] = ModelRef(backend: .anthropicAPI, model: "")
        session = AssistantSession(services: services, notch: NotchModel(), settings: settings, now: { Date() })
    }

    private var thread: AssistantThread { session.fresh }
    private var states: [DraftFile.State] { thread.draft.files.map(\.state) }

    private func add(_ names: String..., to thread: AssistantThread? = nil) {
        session.attacher.add(names.map { URL(fileURLWithPath: "/files/\($0)") }, to: thread ?? session.fresh)
    }

    private func wait(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    // MARK: Coming in

    @Test func showsAFileAtOnceAndSendsItWithTheQuestion() async {
        add("a.pdf", "folder")
        #expect(thread.draft.files.map(\.file.name) == ["a.pdf", "folder"])
        #expect(states == [.adding, .adding])
        await wait { !thread.draft.isAdding }
        #expect(thread.draft.files[0].file.measure == L("2 páginas", "2 pages"))
        #expect(thread.draft.files[1].problem == FileReadingError.folder.localizedDescription)

        let file = thread.draft.files[0].file, asked = thread
        asked.submit()
        await wait { assistant.sent.count == 1 }
        #expect(assistant.sent[0].context.files == [file])
        #expect(asked.turns.last?.files == [file])
        #expect(asked.draft.isEmpty)
    }

    @Test func aQuestionSentTooEarlyWaitsForItsFiles() async {
        let asked = thread
        asked.draft.text = "Read it"
        add("slow.pdf")
        asked.submit()
        #expect(asked.isWaitingForFiles)
        #expect(!asked.isRunning)
        files.open()
        await wait { assistant.sent.count == 1 }
        #expect(assistant.sent[0].context.files.count == 1)
        #expect(!asked.isWaitingForFiles)
    }

    /// It is another question without it, and sending that one is for the person to say.
    @Test func takingTheFileAwayStopsTheWaiting() async {
        thread.draft.text = "Read it"
        add("slow.pdf")
        thread.submit()
        session.attacher.remove(thread.draft.files[0].id, from: thread)
        #expect(!thread.isWaitingForFiles && thread.draft.text == "Read it")
        add("a.pdf")
        await wait { !thread.draft.isAdding }
        #expect(assistant.sent.isEmpty && !thread.isRunning)
    }

    @Test func whatWasErasedInTheSettingsLeavesTheField() async {
        add("a.pdf", "folder")
        await wait { !thread.draft.isAdding }
        await session.attacher.dropErased(from: thread)
        #expect(thread.draft.files.count == 2)
        stored.urls.withLock { $0 = [:] }
        await session.attacher.dropErased(from: thread)
        // The other one never got in, and says why.
        #expect(thread.draft.files.map(\.file.name) == ["folder"])
    }

    @Test func aFileThatFailsMeanwhileLeavesTheDecisionToThePerson() async {
        thread.draft.text = "Read it"
        add("slow")
        thread.submit()
        files.open()
        await wait { !thread.draft.isAdding }
        #expect(!thread.isWaitingForFiles)
        #expect(assistant.sent.isEmpty)
        #expect(thread.draft.text == "Read it")
        #expect(thread.draft.canSend)
    }

    @Test func tooManyAreRefusedInOneSentence() async {
        session.attacher.add((0..<12).map { URL(fileURLWithPath: "/files/\($0).pdf") }, to: thread)
        #expect(thread.draft.files.count == Attacher.limit)
        #expect(session.attacher.problem == .tooMany)
        await wait { !thread.draft.isAdding }
        session.attacher.remove(thread.draft.files[0].id, from: thread)
        #expect(session.attacher.problem == nil)
        #expect(thread.draft.files.count == Attacher.limit - 1)
        await wait { stored.urls.withLock { $0.count } == Attacher.limit - 1 }
    }

    @Test func filesDroppedDuringAnAnswerWaitForTheNextQuestion() async {
        session.accept(AssistantDraft(text: "Hello", sendsNow: true))
        await wait { assistant.sent.count == 1 }
        let running = session.running[0]
        add("a.pdf", to: running)
        await wait { !running.draft.isAdding }
        #expect(running.isRunning)
        #expect(assistant.sent[0].context.files.isEmpty)
        #expect(running.draft.files.count == 1)
    }

    @Test func otherScreensLeaveFilesInANewQuestion() async {
        session.accept(AssistantDraft(text: "Mine", files: [URL(fileURLWithPath: "/files/a.pdf")]))
        await wait { !thread.draft.isAdding }
        #expect(thread.draft.text == "Mine")
        #expect(states == [.ready])
    }

    // MARK: What the model opens

    @Test func onlyWhatTheModelDoesNotOpenIsReadAhead() async {
        add("a.pdf", "long.docx", "locked.docx")
        await wait { thread.draft.files.filter { $0.length != nil || $0.problem != nil }.count == 2 }
        #expect(files.read.sorted() == ["locked.docx", "long.docx"])
        #expect(states == [.ready, .ready, .unreadable(FileReadingError.locked.localizedDescription)])
        #expect(!thread.draft.files[2].goesAlong)
        #expect(thread.draft.files[1].note(for: .of(.anthropicAPI)) == L("só o texto", "text only"))
        #expect(thread.draft.files[1].note(for: .of(.claudeCLI)) == L("só o começo", "only the beginning"))
    }

    @Test func anotherModelIsAskedAgain() async {
        session.models.selection = ModelRef(backend: .claudeCLI, model: "")
        add("locked.pdf")
        await wait { thread.draft.files[0].problem != nil }
        // This one opens the PDF itself.
        session.models.selection = ModelRef(backend: .anthropicAPI, model: "")
        session.attacher.prepare(thread)
        #expect(states == [.ready])
        session.models.selection = ModelRef(backend: .claudeCLI, model: "")
        session.attacher.prepare(thread)
        await wait { thread.draft.files[0].problem != nil }
    }

    // MARK: Asking again

    @Test func editingAQuestionKeepsItsFiles() async {
        add("a.pdf")
        await wait { !thread.draft.isAdding }
        let asked = thread, file = asked.draft.files[0].file
        asked.submit()
        await wait { assistant.sent.count == 1 }
        assistant.sent[0].continuation.finish()
        await wait { !asked.isRunning }

        asked.beginEditing()
        #expect(asked.draft.files.map(\.file) == [file])
        session.attacher.remove(file.id, from: asked)
        asked.endEditing()
        #expect(await stored.url(for: file.id) != nil, "the question that was asked still has it")
        asked.retry()
        await wait { assistant.sent.count == 2 }
        #expect(assistant.sent[1].context.files == [file])
    }

    @Test func saysWhichFileIsBeingRead() async throws {
        add("a.docx")
        await wait { !thread.draft.isAdding }
        let asked = thread, file = asked.draft.files[0].file
        asked.submit()
        await wait { assistant.sent.count == 1 }
        assistant.sent[0].continuation.yield(.reading(file))
        await wait { asked.progress == L("Lendo a.docx", "Reading a.docx") }
        assistant.sent[0].continuation.yield(.reading(nil))
        await wait { asked.progress == L("Pensando", "Thinking") }
    }

    @Test func opensAFileOrSaysThatItIsGone() async throws {
        let file = FileAttachment(name: "a.pdf", kind: .document, mimeType: "application/pdf")
        await #expect(throws: FileReadingError.missing) { try await session.open(file) }
        stored.add(file, from: URL(fileURLWithPath: "/files/a.pdf"))
        try await session.open(file)
        #expect(system.opened == [URL(fileURLWithPath: "/files/a.pdf")])
    }
}
