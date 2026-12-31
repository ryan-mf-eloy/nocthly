import Foundation
import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import Observation

/// Where a note can be sent: a service, and which account of it when there is more than one.
struct NoteDestination: Hashable {
    var config: ConnectionConfig
    var name: String
    var account: String?
}

/// The list, the search and which note is open.
///
/// The person decides once whether the list is beside the note, and that is remembered. Three things show the note
/// differently for a while without changing the choice: a route with a note, which came from elsewhere for that note
/// alone; a click in a text that needs the width; and a search, which has to show what it found.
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
    /// Every note, also those outside the project in use: links reach them, and one of them may be open.
    private(set) var items: [NoteItem] = []
    private(set) var document: NoteDocument?
    /// Usually the open note. It runs ahead of it while an arrow key is held down.
    private(set) var selectedID: UUID?
    private(set) var focusRequest = FocusRequest(target: .list, number: 0)
    @ObservationIgnored private var answeredFocus = 0
    /// Search results, or `nil` when there is no search.
    private(set) var hits: [NoteItem]?
    private(set) var searchFailure: String?
    /// The notes that led to this one through links, the oldest first.
    private(set) var trail: [UUID] = []
    /// The connected services a note can be sent to.
    private(set) var destinations: [NoteDestination] = []
    private var showsList = true
    private var isMakingRoom = false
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
    let desk: ProjectDesk
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private let instructions: () -> String
    @ObservationIgnored private let autosaveDelay: Duration
    @ObservationIgnored private let searchDelay: Duration
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored let session: NotesSession
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// Looks for the meeting a new note was begun in.
    @ObservationIgnored private var lookup: Task<Void, Never>?
    /// Notes going to another project, one after the other.
    @ObservationIgnored private var moving: Task<Void, Never>?
    @ObservationIgnored private var moves = 0
    /// The last route this screen asked for itself: following it would start again what it has just done.
    @ObservationIgnored private var ownRoute: NotchRoute?
    /// The list gives way to each text once. Whoever brings it back wants it there.
    @ObservationIgnored private var madeRoomFor: UUID?
    /// The names come in one after another only the first time.
    @ObservationIgnored var hasListEntered = false
    /// The person was writing in the note when they asked for the AI.
    @ObservationIgnored var asksFromText = false

    init(
        services: AppServices, notch: NotchModel, instructions: @escaping () -> String = { "" },
        now: @escaping () -> Date = Date.init, autosaveDelay: Duration = .milliseconds(400),
        searchDelay: Duration = .milliseconds(140), settleDelay: Duration = .milliseconds(90), defaults: UserDefaults? = nil
    ) {
        self.services = services
        self.notch = notch
        self.instructions = instructions
        self.now = now
        self.autosaveDelay = autosaveDelay
        self.searchDelay = searchDelay
        self.settleDelay = settleDelay
        desk = services.projectDesk
        session = NotesSession.current(for: services, defaults: defaults)
        showsList = session.showsList
    }

    private var saver: NoteSaver { session.saver }

    var isListVisible: Bool { isSearching || isListOpen }
    private var isListOpen: Bool { hasList && showsList && !isMakingRoom && !isAlone }

    /// There is something to choose from. A first note is just a page.
    var hasList: Bool { items.contains { isListed($0.note) } }

    private var isAlone: Bool { if case .notes(.some) = notch.state.route { true } else { false } }

    var terms: [String] { NoteSearchText.terms(in: query) }
    var isSearching: Bool { !terms.isEmpty }

    /// What the list shows. A new note is there from the start, before it has anything to save.
    var visibleItems: [NoteItem] {
        if isSearching, let hits { return hits }
        let listed = projectID == nil ? items : items.filter { isListed($0.note) }
        guard let document, !document.isStored, isListed(document.note) else { return listed }
        return listed.placing(document.note)
    }

    // MARK: Project

    /// `nil` lists everything.
    var projectID: UUID? { desk.current?.id }

    func isListed(_ note: Note) -> Bool { projectID == nil || note.projectID == projectID }

    /// Only told where the notes of every project are together.
    func project(of item: NoteItem) -> Project? { projectID == nil ? desk.project(item.note.projectID) : nil }

    /// Another project is in use. What is open stays open until the person leaves it, but a page with nothing in it
    /// belongs nowhere yet.
    func followProject() {
        if isSearching { search(after: .zero) }
        guard phase == .ready, let document, !document.isStored, document.isBlank else { return }
        if hasList, !notch.hasKeyboard { openDefault() } else { document.setProject(projectID) }
    }

    /// Moves at once on the screen, and offers the way back for a few seconds.
    func move(_ id: UUID, to project: UUID?) {
        let isOpen = document?.id == id
        guard let note = isOpen ? document?.note : items.first(where: { $0.id == id })?.note, note.projectID != project else { return }
        if isOpen { document?.setProject(project) }
        // It is written with its project when there is something to write.
        if isOpen, document?.isStored == false { return }
        place(id, in: project)
        let name = desk.project(project)?.name
        toast = NToastItem(name.map { L("Agora em \($0)", "Now in \($0)") } ?? L("Fora do projeto", "Out of the project"), symbol: "checkmark") {
            [weak self] in self?.move(id, to: note.projectID)
        }
        moves += 1
        moving = Task { [previous = moving] in
            await previous?.value
            // The repository only moves what it already has.
            await saver.finish()
            do {
                try await services.projects.assign(.note(id), to: project)
            } catch {
                toast = NToastItem(L("Não foi possível mover a nota", "The note could not be moved"), symbol: "exclamationmark.triangle")
                Task { await reload() }
            }
        }
    }

    // MARK: Event

    /// What the person says about the open note. The app does not think about it again.
    func link(to event: CalendarEvent?) {
        lookup?.cancel()
        guard let document else { return }
        put(document, with: event.map(LinkedEvent.init))
    }

    private func put(_ document: NoteDocument, with event: LinkedEvent?) {
        guard document.note.event != event else { return }
        document.setEvent(event)
        // It is written with its event when there is something to write.
        guard document.isStored else { return }
        if var note = saver.failures[document.id]?.note {
            note.event = event
            saver.save(note)
        }
        saver.link(document.id, to: event)
    }

    /// A note begun during a meeting of the calendar is about it, until the person says otherwise.
    private func findEvent(for document: NoteDocument) {
        lookup?.cancel()
        lookup = Task { [weak self, services, now] in
            guard await services.calendarAccess() == .granted, let event = await services.calendar.meetingNow(now()), !Task.isCancelled,
                  document.note.event == nil, document.note.meetingID == nil
            else { return }
            self?.put(document, with: LinkedEvent(event))
        }
    }

    private func place(_ id: UUID, in project: UUID?) {
        items = items.map { $0.id == id ? $0.moved(to: project) : $0 }
        hits = hits?.map { $0.id == id ? $0.moved(to: project) : $0 }.filter { isListed($0.note) }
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
            await moving?.value
            let mark = (saver.mark, moves)
            let loaded = await [NoteItem].reading(try await services.notes.notes(), reusing: items)
            try Task.checkCancellation()
            // Something was edited, written or moved meanwhile, so this list may be older than the screen.
            if mark == (saver.mark, moves) { return take(loaded) }
        }
    }

    private func take(_ loaded: [NoteItem]) {
        var loaded = loaded
        for failure in saver.failures.values { loaded = loaded.placing(failure.note) }
        if loaded != items { items = loaded }
        trail.removeAll { id in !loaded.contains { $0.id == id } }
        guard let document else { return }
        if let stored = loaded.first(where: { $0.id == document.id }) {
            document.adopt(stored.note)
        } else if document.isStored, !document.hasUnsavedText {
            // Deleted somewhere else.
            document.discard()
            self.document = nil
            openNext()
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
        case .link: L("Não foi possível mudar o evento da nota", "The event of the note could not be changed")
        }
        toast = NToastItem(message, symbol: "exclamationmark.triangle")
        Task {
            await reload()
            guard case .delete(let id) = change, let document, !document.isStored, document.isBlank else { return }
            // The blank page was only there because the note was gone.
            isMakingRoom = false
            select(id)
        }
    }

    // MARK: Where we are

    func follow(_ route: NotchRoute) {
        let isOwn = route == ownRoute
        ownRoute = nil
        guard !isOwn, phase == .ready, case .notes(let id) = route else { return }
        trail = []
        guard let id else {
            if document == nil { openDefault() }
            return focus(.list)
        }
        query = ""
        if document?.id != id {
            if let item = items.first(where: { $0.id == id }) {
                open(item.note)
            } else {
                open(Note(id: id, createdAt: now(), updatedAt: now(), projectID: projectID), isStored: false)
            }
        }
        focus(.editor)
        // Without a list to go back to, the note is not alone for the time being: Esc has nothing to bring back.
        if !showsList { go(to: nil) }
    }

    /// Changes the route without following it.
    private func go(to note: UUID?) {
        let route = NotchRoute.notes(note: note)
        guard route != notch.state.route else { return }
        ownRoute = route
        notch.send(.open(route))
    }

    func toggleList() {
        let shows = !isListVisible
        if !shows { query = "" }
        isMakingRoom = false
        showsList = shows
        session.showsList = shows
        if shows { go(to: nil) }
    }

    /// The person went to the text. The list folds away when the text is wider than what it leaves.
    func makeRoom() {
        guard isListVisible, !isSearching, let document, madeRoomFor != document.id, NoteShape.needsWidth(document.text) else { return }
        madeRoomFor = document.id
        isMakingRoom = true
    }

    /// Where the last link was followed from.
    var previous: NoteItem? { trail.last.flatMap { id in items.first { $0.id == id } } }

    func goBack() {
        guard let previous else { return }
        trail.removeLast()
        open(previous.note)
        focus(.editor)
    }

    /// Catalog ids of the services that can hold a text, those made for it first.
    private static let holders = ["notion", "obsidian", "google-drive", "slack", "gmail", "superhuman", "linear", "github", "gitlab"]

    func followConnections() async {
        for await states in services.connections.states() {
            let accounts = ServiceAccounts(states.map(\.config), catalog: services.connections.catalog())
            let ready = Self.holders.map { id in
                states.filter { $0.config.catalogID == id && $0.config.isEnabled && $0.status.isConnected }.map {
                    NoteDestination(config: $0.config, name: accounts.service(of: $0.config), account: accounts.label(of: $0.id))
                }
            }
            // Three services are enough for a menu, each with all of its accounts.
            let shown = Array(ready.filter { !$0.isEmpty }.prefix(3).joined())
            if destinations != shown { destinations = shown }
        }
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

    func focusSearch() { focus(.search) }

    func focus(_ target: FocusRequest.Target) {
        focusRequest = FocusRequest(target: target, number: focusRequest.number + 1)
    }

    /// The text of the open note is still to take the keyboard. Each request counts once: a note that opens later, by
    /// an arrow in the search for example, leaves the keyboard where it is.
    var awaitsEditor: Bool { focusRequest.target == .editor && focusRequest.number != answeredFocus }

    func editorTookFocus() { answeredFocus = focusRequest.number }

    // MARK: Opening

    /// Opens a note from the list, which is a new start for the way back.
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

    /// Return in the list or in the search: goes to the text of the selected note, or makes the one looked for.
    func enter() {
        guard !isSearching || hits != nil else { return }
        if visibleItems.isEmpty, let title = titleToCreate { return create(title: title) }
        if !visibleItems.contains(where: { $0.id == selectedID }), let first = visibleItems.first { selectedID = first.id }
        settling?.cancel()
        openSelected()
        // The list was only there for the search, which is over.
        if !isListOpen { query = "" }
        if document != nil { focus(.editor) }
    }

    private func openSelected() {
        guard let selectedID, document?.id != selectedID else { return }
        // Search results can be older than what was typed a moment ago, so they come last.
        guard let item = (items + (hits ?? [])).first(where: { $0.id == selectedID }) else { return }
        trail = []
        open(item.note)
    }

    /// The note left open last time. Without notes there is a blank page, which is not kept while nothing is written.
    private func openDefault() {
        let listed = items.filter { isListed($0.note) }
        let last = session.lastNote.flatMap { id in listed.first { $0.id == id } }
        if let item = last ?? listed.max(by: { $0.note.updatedAt < $1.note.updatedAt }) { return open(item.note) }
        open(Note(createdAt: now(), updatedAt: now(), projectID: projectID), isStored: false)
        // The list would push the text aside at the first word.
        isMakingRoom = true
    }

    /// What takes the place of a note that is gone.
    private func openNext(_ next: UUID? = nil) {
        go(to: nil)
        if previous != nil { return goBack() }
        if let next { select(next) } else { openDefault() }
    }

    private func open(_ note: Note, isStored: Bool = true) {
        closeDocument()
        let document = session.unpark(note.id) ?? NoteDocument(
            note, isStored: isStored, saver: saver,
            assist: NoteAssist(text: services.text, backends: services.backends, instructions: instructions),
            autosaveDelay: autosaveDelay, now: now
        )
        // It may have changed while it was away.
        if isStored { document.adopt(note) }
        document.onSave = { [weak self] in self?.noteSaved($0) }
        self.document = document
        selectedID = note.id
        session.document = document
        if isStored { session.lastNote = note.id } else { findEvent(for: document) }
        if isAlone { go(to: note.id) }
    }

    /// The text goes to the saver before anything else opens.
    private func closeDocument() {
        guard let document else { return }
        if document.assist.isUnfinished { return session.park(document) }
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

    /// What the search looks for and no note is called.
    var titleToCreate: String? {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard isSearching, hits != nil, searchFailure == nil, NoteLink(words).target(in: items.filter { isListed($0.note) }) == nil else { return nil }
        return words
    }

    /// Starts a note, ready to be written in.
    func create(title: String = "") {
        trail = []
        query = ""
        // A blank page is as good as another.
        if title.isEmpty, let document, !document.isStored, document.isBlank {
            document.setProject(projectID)
            return write()
        }
        start(Note(body: title.isEmpty ? "" : "# \(title)\n\n", createdAt: now(), updatedAt: now(), projectID: projectID))
    }

    private func start(_ note: Note) {
        open(note, isStored: false)
        if !note.body.isEmpty { document?.storeInitialText() }
        write()
    }

    /// Asks for the keyboard, for the open note.
    private func write() {
        let route = NotchRoute.notes(note: isAlone ? document?.id : nil)
        if route != notch.state.route { ownRoute = route }
        notch.write(in: route)
        focus(.editor)
    }

    // MARK: Links

    /// Opens the note a link points to, or makes it. There is a way back to where the link is.
    func follow(_ link: NoteLink) {
        guard !link.title.isEmpty else { return }
        // The open note may have just changed its title.
        document?.saveNow()
        let origin = document?.id
        let target = link.target(in: items, near: document?.note.projectID)
        guard target == nil || target?.id != origin else { return }
        query = ""
        if let target {
            open(target)
            focus(.editor)
        } else {
            // It continues the note that points to it.
            start(Note(body: link.newBody, createdAt: now(), updatedAt: now(), projectID: document?.note.projectID ?? projectID))
        }
        if let origin, items.contains(where: { $0.id == origin }) { trail.append(origin) }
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
        trail.removeAll { $0 == id }
        session.unpark(id)?.discard()
        saver.delete(id)
        if isOpen { openNext(next) }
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
        isMakingRoom = false
        open(note)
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
                let found = try await services.notes.search(query.trimmingCharacters(in: .whitespaces), in: projectID, limit: 60)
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

private extension ConnectionStatus {
    var isConnected: Bool { if case .connected = self { true } else { false } }
}
