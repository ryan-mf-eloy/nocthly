import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import Observation

/// The list, the search and which note is open.
///
/// The route is the only record of the layout: `.notes(note: nil)` shows the list beside the note, and
/// `.notes(note: id)` shows the note alone. That makes Esc and the back button the same thing.
@Observable
final class NotesModel {
    enum Phase: Equatable {
        case loading, ready
        case failed(message: String)
    }

    struct FocusRequest: Equatable {
        enum Target { case list, search, editor }
        var target: Target
        /// Makes two requests in a row different.
        var number: Int
    }

    private(set) var phase: Phase = .loading
    private(set) var items: [NoteItem] = []
    private(set) var document: NoteDocument?
    /// Usually the open note. It runs ahead of it while an arrow key is held down.
    private(set) var selectedID: UUID?
    private(set) var focusRequest = FocusRequest(target: .list, number: 0)
    /// Search results, or `nil` when there is no search.
    private(set) var hits: [NoteItem]?
    private(set) var searchFailure: String?
    var toast: NToastItem?
    var query = "" {
        didSet { if query != oldValue { search(after: searchDelay) } }
    }

    /// The system's file window shows in screen sharing, so it asks first during a call.
    var confirmsPicker = false {
        // The confirmation closes before it says yes, so a no waits for its turn.
        didSet { if oldValue, !confirmsPicker { Task { answerPicker(false) } } }
    }
    @ObservationIgnored private var pickerAnswer: CheckedContinuation<Bool, Never>?

    let notch: NotchModel
    let services: AppServices
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private let instructions: () -> String
    @ObservationIgnored private let autosaveDelay: Duration
    @ObservationIgnored private let searchDelay: Duration
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored private(set) lazy var session = NotesSession.current(for: services)
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?

    init(
        services: AppServices, notch: NotchModel, instructions: @escaping () -> String = { "" },
        now: @escaping () -> Date = Date.init, autosaveDelay: Duration = .milliseconds(400),
        searchDelay: Duration = .milliseconds(140), settleDelay: Duration = .milliseconds(90)
    ) {
        self.services = services
        self.notch = notch
        self.instructions = instructions
        self.now = now
        self.autosaveDelay = autosaveDelay
        self.searchDelay = searchDelay
        self.settleDelay = settleDelay
    }

    private var saver: NoteSaver { session.saver }

    var isListVisible: Bool {
        if case .notes(.some) = notch.state.route { false } else { true }
    }

    var terms: [String] { NoteSearchText.terms(in: query) }
    var isSearching: Bool { !terms.isEmpty }

    /// What the list shows. A new note is there from the start, before it has anything to save.
    var visibleItems: [NoteItem] {
        if isSearching, let hits { return hits }
        guard let document, !document.isStored else { return items }
        return items.placing(document.note)
    }

    // MARK: Loading

    /// Loads and follows the repository until the surrounding task is cancelled.
    func run() async {
        saver.onFailure = { [weak self] change, error in self?.changeFailed(change, error) }
        saver.onConflict = { [weak self] in self?.conflictKept() }
        saver.retryFailures()
        // Listens first, so that nothing changed during the first reading is missed.
        let changes = services.notes.changes()
        await load()
        for await _ in changes {
            if Task.isCancelled { return }
            await reload()
        }
    }

    func load() async {
        if case .failed = phase { phase = .loading }
        do {
            try await read()
            phase = .ready
            follow(notch.state.route)
        } catch {
            if !Task.isCancelled, phase != .ready { phase = .failed(message: error.localizedDescription) }
        }
    }

    /// A failed reading keeps what is on screen: the next change tries again.
    func reload() async {
        guard phase == .ready else { return await load() }
        try? await read()
        if isSearching { search(after: .zero) }
    }

    private func read() async throws {
        while true {
            await saver.finish()
            let mark = saver.mark
            let loaded = await [NoteItem].reading(try await services.notes.notes(), reusing: items)
            try Task.checkCancellation()
            // Something was edited or written meanwhile, so this list may be older than the screen.
            if mark == saver.mark { return take(loaded) }
        }
    }

    private func take(_ loaded: [NoteItem]) {
        var loaded = loaded
        for failure in saver.failures.values { loaded = loaded.placing(failure.note) }
        if loaded != items { items = loaded }
        guard let document else { return }
        if let stored = loaded.first(where: { $0.id == document.id }) {
            document.adopt(stored.note)
        } else if document.isStored, !document.hasUnsavedText {
            // Deleted somewhere else.
            document.discard()
            openDefault()
            toast = NToastItem(L("Esta nota foi apagada", "This note was deleted"), symbol: "trash")
        }
    }

    func conflictKept() {
        toast = NToastItem(
            L("A nota mudou em outro lugar. A outra versão ficou em uma cópia.", "The note changed elsewhere. The other version is in a copy."),
            symbol: "doc.on.doc"
        )
    }

    private func changeFailed(_ change: NoteSaver.Change, _ error: any Error) {
        let message = switch change {
        case .delete: L("Não foi possível apagar a nota", "The note could not be deleted")
        case .pin, .save: L("Não foi possível fixar a nota", "The note could not be pinned")
        }
        toast = NToastItem(message, symbol: "exclamationmark.triangle")
        Task { await reload() }
    }

    // MARK: Where we are

    func follow(_ route: NotchRoute) {
        guard phase == .ready, case .notes(let id) = route else { return }
        guard let id else {
            if document == nil { openDefault() }
            focus(.list)
            return
        }
        query = ""
        if document?.id == id {
            focus(.editor)
        } else if let item = items.first(where: { $0.id == id }) {
            open(item.note)
            focus(.editor)
        } else {
            start(Note(id: id, createdAt: now(), updatedAt: now()))
        }
    }

    func toggleList() {
        guard let document else { return }
        notch.send(.open(.notes(note: isListVisible ? document.id : nil)))
    }

    func showList() {
        if !isListVisible { notch.send(.open(.notes(note: nil))) }
    }

    /// Waits for the person's answer to `confirmsPicker`.
    func confirmPicker() async -> Bool {
        answerPicker(false)
        return await withCheckedContinuation {
            pickerAnswer = $0
            confirmsPicker = true
        }
    }

    func answerPicker(_ opens: Bool) {
        pickerAnswer?.resume(returning: opens)
        pickerAnswer = nil
    }

    /// The screen is going away: nothing may be lost or keep running.
    func leave() {
        confirmsPicker = false
        searching?.cancel()
        settling?.cancel()
        closeDocument()
        document = nil
        selectedID = nil
    }

    /// Saves without closing anything, for when the panel starts to close.
    func saveNow() { document?.saveNow() }

    func focusSearch() {
        showList()
        focus(.search)
    }

    private func focus(_ target: FocusRequest.Target) {
        focusRequest = FocusRequest(target: target, number: focusRequest.number + 1)
    }

    // MARK: Opening

    /// Opens a note from the list.
    /// - Parameter isHeld: an arrow key is repeating; the note opens when it stops.
    func select(_ id: UUID, isHeld: Bool = false) {
        settling?.cancel()
        selectedID = id
        guard document?.id != id else { return }
        guard isHeld else { return openSelected() }
        settling = Task { [settleDelay] in
            try? await Task.sleep(for: settleDelay)
            if !Task.isCancelled { openSelected() }
        }
    }

    /// A click on a note of the list, which then answers to the arrows.
    func pick(_ id: UUID) {
        select(id)
        focus(.list)
    }

    func move(by step: Int, isHeld: Bool = false) {
        guard let id = visibleItems.moving(from: selectedID, by: step) else { return }
        select(id, isHeld: isHeld)
    }

    /// Return in the list or in the search: goes to the text of the selected note.
    func enter() {
        if !visibleItems.contains(where: { $0.id == selectedID }), let first = visibleItems.first { selectedID = first.id }
        settling?.cancel()
        openSelected()
        if document != nil { focus(.editor) }
    }

    private func openSelected() {
        guard let selectedID, document?.id != selectedID else { return }
        // Search results can be older than what was typed a moment ago, so they come last.
        guard let item = (items + (hits ?? [])).first(where: { $0.id == selectedID }) else { return }
        open(item.note)
    }

    private func openDefault() {
        let last = session.lastNote.flatMap { id in items.first { $0.id == id } }
        guard let item = last ?? items.max(by: { $0.note.updatedAt < $1.note.updatedAt }) else {
            document = nil
            selectedID = nil
            return
        }
        open(item.note)
    }

    private func open(_ note: Note, isStored: Bool = true) {
        closeDocument()
        let assist = NoteAssist(text: services.text, backends: services.backends, instructions: instructions)
        let document = NoteDocument(
            note, isStored: isStored, saver: saver, assist: assist, autosaveDelay: autosaveDelay, now: now
        )
        document.onSave = { [weak self] in self?.noteSaved($0) }
        self.document = document
        selectedID = note.id
        session.document = document
        if isStored { session.lastNote = note.id }
    }

    /// The text goes to the saver before anything else opens.
    private func closeDocument() {
        guard let document else { return }
        let isAbandoned = document.close()
        guard isAbandoned else { return }
        items.removeAll { $0.id == document.id }
        if session.lastNote == document.id { session.lastNote = nil }
        if document.isStored { saver.delete(document.id) }
    }

    private func noteSaved(_ note: Note) {
        items = items.placing(note)
        session.lastNote = note.id
    }

    // MARK: Changing the list

    /// Starts a note. In the list, it opens beside it; alone, it takes the place of the open one.
    /// - Parameter body: text to start with, e.g. the title of a link that led nowhere.
    func create(body: String = "") {
        query = ""
        let note = Note(body: body, createdAt: now(), updatedAt: now())
        let isAlone = !isListVisible
        start(note)
        if isAlone { notch.send(.open(.notes(note: note.id))) }
    }

    private func start(_ note: Note) {
        open(note, isStored: false)
        if !note.body.isEmpty { document?.storeInitialText() }
        focus(.editor)
    }

    func togglePin(_ id: UUID) {
        let isPinned = !isPinned(id)
        let isNew = document?.id == id && document?.isStored == false
        if document?.id == id { document?.setPinned(isPinned) }
        guard !isNew else { return }
        items = .inOrder(items.map { $0.id == id ? $0.pinned(isPinned) : $0 })
        hits = hits?.map { $0.id == id ? $0.pinned(isPinned) : $0 }
        if var note = saver.failures[id]?.note {
            note.isPinned = isPinned
            saver.save(note)
        } else {
            saver.setPinned(isPinned, id: id)
        }
    }

    func isPinned(_ id: UUID) -> Bool {
        if let document, document.id == id { return document.note.isPinned }
        return items.first { $0.id == id }?.note.isPinned ?? false
    }

    /// Deletes at once and offers to bring it back for a few seconds.
    func delete(_ id: UUID) {
        let isOpen = document?.id == id
        guard let note = isOpen ? document?.current : items.first(where: { $0.id == id })?.note else { return }
        let isEmptyDraft = isOpen && document?.isStored == false && document?.isBlank == true
        let next = visibleItems.neighbour(of: id)

        if isOpen {
            document?.discard()
            document = nil
            selectedID = nil
        }
        items.removeAll { $0.id == id }
        hits?.removeAll { $0.id == id }
        if session.lastNote == id { session.lastNote = nil }
        saver.delete(id)
        if isOpen, let next { select(next) }
        showList()
        guard !isEmptyDraft else { return }
        toast = NToastItem(L("Nota apagada", "Note deleted"), symbol: "trash", duration: 6) { [weak self] in
            self?.restore(note, reopens: isOpen)
        }
    }

    /// The note comes back with its text, dates and place in the list.
    func restore(_ note: Note, reopens: Bool) {
        saver.save(note)
        items = items.placing(note)
        if isSearching { search(after: .zero) }
        guard reopens else { return }
        if isListVisible { open(note) } else { notch.send(.open(.notes(note: note.id))) }
    }

    // MARK: Search

    func retrySearch() { search(after: .zero) }

    private func search(after delay: Duration) {
        searching?.cancel()
        let terms = terms
        guard !terms.isEmpty else {
            hits = nil
            searchFailure = nil
            return
        }
        searching = Task { [query] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            do {
                let found = try await services.notes.search(query.trimmingCharacters(in: .whitespaces), limit: 60)
                guard !Task.isCancelled else { return }
                searchFailure = nil
                hits = found.map { hit in
                    NoteItem(hit.note, excerpt: NoteSearchText.excerpt(for: terms, snippet: hit.snippet, body: hit.note.body))
                }
            } catch {
                guard !Task.isCancelled else { return }
                hits = []
                searchFailure = error.localizedDescription
            }
        }
    }
}
