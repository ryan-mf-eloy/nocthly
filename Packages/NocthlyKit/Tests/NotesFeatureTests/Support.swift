import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyEditor
@testable import NotesFeature
import Testing

struct TestFailure: LocalizedError {
    var errorDescription: String? { "disk full" }
}

/// Holds whoever waits until it is opened.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// The connections of the demo, with a catalogue.
struct ConnectionsOfACatalogue: ConnectionManaging {
    let entries: [CatalogEntry]
    private let inner = DemoConnections([])

    init(entries: [CatalogEntry]) { self.entries = entries }

    func catalog() -> [CatalogEntry] { entries }
    func states() -> AsyncStream<[ConnectionState]> { inner.states() }
    func currentStates() async -> [ConnectionState] { inner.currentStates() }
    func save(_ config: ConnectionConfig, secret: String?) async throws { inner.save(config, secret: secret) }
    func remove(id: UUID) async throws { inner.remove(id: id) }
    func connect(id: UUID) async { inner.connect(id: id) }
    func disconnect(id: UUID) async { inner.disconnect(id: id) }
    func appResource(uri: String, connectionID: UUID) async throws -> AppResource { inner.appResource(uri: uri, connectionID: connectionID) }
    func callFromApp(tool: String, arguments: JSONValue, connectionID: UUID) async throws -> ToolResult { .text("", callID: "app") }
    func tools() async -> [ToolDescriptor] { inner.tools() }
    func call(_ call: ToolCall) async throws -> ToolResult { inner.call(call) }
}

/// An in-memory repository that remembers what was asked, and can be slow or fail.
final class RecordingNotes: NotesRepository {
    struct State {
        var notes: [UUID: Note] = [:]
        var log: [String] = []
        var failsToWrite = false
        var writeGate: Gate?
        var readGate: Gate?
        var searches: [String] = []
    }

    let state: MutexBox<State>
    private let broadcaster = ChangeBroadcaster<Void>()

    init(_ notes: [Note] = []) {
        state = MutexBox(State(notes: Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })))
    }

    var log: [String] { state.withLock { $0.log } }
    func stored(_ id: UUID) -> Note? { state.withLock { $0.notes[id] } }

    /// A change that does not come from the screen.
    func changeOutside(_ change: @Sendable (inout [UUID: Note]) -> Void) {
        state.withLock { change(&$0.notes) }
        broadcaster.send(())
    }

    func notes(in projectID: UUID?) async throws -> [Note] {
        let (list, gate) = state.withLock { (Array($0.notes.values), $0.readGate) }
        await gate?.wait()
        return list
    }

    func note(id: UUID) async throws -> Note? { stored(id) }

    func save(_ note: Note) async throws {
        try await write("save \(note.body)\(note.isPinned ? " (pinned)" : "")") { notes in
            var note = note
            // As the store does: only `assign` moves a note that exists.
            if let known = notes[note.id] { (note.projectID, note.event) = (known.projectID, known.event) }
            notes[note.id] = note
        }
    }

    func link(_ id: UUID, to event: LinkedEvent?) async throws {
        try await write("link \(event?.title ?? "none")") { $0[id]?.event = event }
    }

    func delete(id: UUID) async throws {
        try await write("delete \(stored(id)?.body ?? "")") { $0[id] = nil }
    }

    private func write(_ entry: String, _ change: @Sendable (inout [UUID: Note]) -> Void) async throws {
        await state.withLock { $0.writeGate }?.wait()
        try state.withLock { state in
            if state.failsToWrite { throw TestFailure() }
            state.log.append(entry)
            change(&state.notes)
        }
        broadcaster.send(())
    }

    func search(_ query: String, in projectID: UUID?, limit: Int) async throws -> [NoteSearchHit] {
        state.withLock { state in
            state.searches.append(query)
            return state.notes.values.filter { $0.body.localizedCaseInsensitiveContains(query) && (projectID == nil || $0.projectID == projectID) }
                .sorted { $0.updatedAt > $1.updatedAt }.prefix(limit).map { NoteSearchHit(note: $0, snippet: "") }
        }
    }

    func changes() -> AsyncStream<Void> { broadcaster.stream() }
}

/// Writes a fixed answer in pieces, and remembers what it was asked.
struct FakeWriter: TextGenerating {
    var pieces: [String] = []
    var failure: AgentError?
    /// Never finishes after the last piece.
    var hangs = false
    let prompts = MutexBox<[String]>([])

    func generate(system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose) async throws -> String {
        pieces.last ?? ""
    }

    func streamText(
        system: String, prompt: String, images: [ImageAttachment], purpose: ModelPurpose
    ) -> AsyncThrowingStream<String, any Error> {
        prompts.withLock { $0.append(prompt) }
        return AsyncThrowingStream { continuation in
            for piece in pieces { continuation.yield(piece) }
            if let failure { continuation.finish(throwing: failure) } else if !hangs { continuation.finish() }
        }
    }
}

/// Changes the document like the real editor does, with one step of undo for each change.
@MainActor
final class FakeEditor: NoteEditing {
    weak var document: NoteDocument?
    var isMounted = true
    var selectedText = ""
    private(set) var marks: [EditorMark?] = []
    private(set) var calls: [NoteAIEdit] = []
    private var steps: [String] = []

    func replaceSelection(with markdown: String) {
        calls.append(.selection(markdown))
        guard let text = document?.text, let range = text.range(of: selectedText) else { return }
        write(text.replacingCharacters(in: range, with: markdown))
    }

    func replaceAll(with markdown: String) {
        calls.append(.everything(markdown))
        write(markdown)
    }

    func undo() {
        if let text = steps.popLast() { document?.edit(text) }
    }

    /// The note was opened again: there is nothing to undo.
    func forgetSteps() { steps = [] }

    func mark(_ mark: EditorMark?) { marks.append(mark) }

    private func write(_ text: String) {
        guard let document else { return }
        steps.append(document.text)
        document.edit(text)
    }
}

/// Counts how many times the system's file window opened.
@MainActor
final class PickerSystem: SystemActions {
    var image: URL?
    private(set) var picks = 0
    func pickImage() async -> URL? {
        picks += 1
        return image
    }
    func pickFolder(prompt: String) async -> URL? { nil }
    func open(_ url: URL) {}
    func copyToClipboard(_ text: String) {}
    func copyImageToClipboard(_ png: Data) {}
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func beginRecording() {}
    func setLaunchAtLogin(_ enabled: Bool) throws {}
    func runStealthProbe() async -> StealthStatus { .hidden }
    var stealthStatus: StealthStatus { .hidden }
    func quit() {}
}

let day: TimeInterval = 86_400
let start = Date(timeIntervalSince1970: 1_800_000_000)

func note(_ body: String, age: TimeInterval = 0, pinned: Bool = false, meeting: UUID? = nil) -> Note {
    Note(body: body, isPinned: pinned, createdAt: start.addingTimeInterval(-age), updatedAt: start.addingTimeInterval(-age), meetingID: meeting)
}

/// Waits for something that happens in another task.
@MainActor
func eventually(_ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
    for _ in 0..<5_000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
    #expect(condition(), comment, sourceLocation: sourceLocation)
}

/// A screen model with a repository of its own, loaded and following it.
@MainActor
final class Screen {
    let repository: RecordingNotes
    let notch = NotchModel()
    let services: AppServices
    private(set) var model: NotesModel
    private var running: Task<Void, Never>?

    convenience init(
        _ notes: [Note] = [], route: UUID? = nil, text: any TextGenerating = FakeWriter(), adjust: (inout AppServices) -> Void = { _ in }
    ) {
        self.init(notes, route: route, text: text) { services, _ in adjust(&services) }
    }

    /// - Parameter adjust: also receives the repository, for services that need the notes.
    init(
        _ notes: [Note], route: UUID?, text: any TextGenerating = FakeWriter(), adjust: (inout AppServices, RecordingNotes) -> Void
    ) {
        repository = RecordingNotes(notes)
        var services = AppServices.demo(isEmpty: true)
        adjust(&services, repository)
        services.notes = repository
        services.text = text
        self.services = services
        notch.send(.open(.notes(note: route)))
        model = Self.model(services, notch)
    }

    private static func model(_ services: AppServices, _ notch: NotchModel) -> NotesModel {
        NotesModel(
            services: services, notch: notch, now: { start.addingTimeInterval(day) },
            autosaveDelay: .milliseconds(20), searchDelay: .milliseconds(10), settleDelay: .milliseconds(10)
        )
    }

    func load() async {
        running = Task { [model] in await model.run() }
        await eventually { self.model.phase != .loading }
    }

    /// The panel closes and opens again, with a new view and model.
    func reopen() async {
        close()
        model = Self.model(services, notch)
        await load()
    }

    func close() {
        running?.cancel()
        model.leave()
    }

    var titles: [String] { model.visibleItems.map { $0.headline.title ?? "" } }
}
