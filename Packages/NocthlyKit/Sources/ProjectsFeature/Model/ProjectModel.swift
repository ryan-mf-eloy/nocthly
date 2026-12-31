import Foundation
import NocthlyCore
import Observation

/// The page of one project: what is in it, what the assistant is told about it and what it may use.
@Observable
final class ProjectModel {
    enum Phase: Equatable { case loading, loaded, missing, failed }

    /// What is open over the page.
    enum Panel: Hashable { case palette, connections, deletion }

    let id: UUID
    let desk: ProjectDesk
    let notch: NotchModel
    private(set) var phase = Phase.loading
    private(set) var project: Project?
    private(set) var items: [ProjectItem] = []
    private(set) var connections: [ConnectionConfig] = []
    /// What tells the accounts of one service apart.
    var accounts: ServiceAccounts { ServiceAccounts(connections, catalog: services.connections.catalog()) }
    /// `nil` shows every kind.
    var kind: ProjectKind?
    var panel: Panel?
    /// Of a switch, which has nobody to throw to.
    var failure: (any Error)?
    /// Saves itself a moment after the last key.
    var context = "" { didSet { if context != oldValue, context != saved { saveSoon() } } }

    /// The context could not be written. It stays in the field, and goes with the next change or when asked to.
    private(set) var isUnsaved = false

    /// The text in the repository, as far as this page knows.
    @ObservationIgnored private var saved = ""
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var changing: Task<Void, any Error>?
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let patience: Duration

    /// - Parameter patience: how long after the last key the context is saved.
    init(
        _ id: UUID, services: AppServices, notch: NotchModel, patience: Duration = .milliseconds(600), now: @escaping () -> Date = { Date() }
    ) {
        self.id = id
        self.services = services
        self.notch = notch
        self.patience = patience
        self.now = now
        desk = services.projectDesk
        // What is known is shown at once: only its contents have to be read.
        if let known = desk.project(id) { adopt(known) }
    }

    /// Whether a panel is open, for the view that shows it.
    subscript(shows panel: Panel) -> Bool {
        get { self.panel == panel }
        set { self.panel = newValue ? panel : nil }
    }

    var glance: ProjectGlance { ProjectGlance(items) }
    /// There are terms, memories or knowledge that only count here. They go with it.
    private(set) var isKnown = false

    /// What becomes of everything when it is deleted.
    var farewell: String {
        isKnown ? glance.farewell + " " + L("Só some o que o assistente sabe dele.", "Only what the assistant knows about it goes away.") : glance.farewell
    }

    var isInUse: Bool { desk.current?.id == id }

    /// Those of the kind that was chosen, as long as there are any.
    var shown: [ProjectDays] {
        ProjectDays.groups(kind == nil ? items : items.filter { ProjectKind($0.id) == kind }, now: now())
    }

    func time(of item: ProjectItem) -> String { ProjectDays.time(of: item, now: now()) }

    /// Runs while the page is open.
    func follow() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.services.followProjects { await self.load() } }
            group.addTask {
                for await states in self.services.connections.states() { await self.adopt(states) }
            }
        }
    }

    func load() async {
        do {
            guard let project = try await services.projects.project(id: id) else {
                phase = .missing
                return
            }
            items = try await services.projects.items(in: id, limit: .max)
            if let kind, glance[kind] == 0 { self.kind = nil }
            adopt(project)
            phase = .loaded
            isKnown = await knowsSomething()
        } catch {
            // What is on screen stays: it is still true enough to work with.
            if !Task.isCancelled, phase != .loaded { phase = .failed }
        }
    }

    private func knowsSomething() async -> Bool {
        if (try? await services.glossary?.terms(in: id))?.contains(where: { $0.projectID == id }) == true { return true }
        if (try? await services.memories?.memories(in: id))?.contains(where: { $0.projectID == id }) == true { return true }
        return (try? await services.knowledge?.sources(in: id))?.contains { $0.projectID == id } == true
    }

    private func adopt(_ project: Project) {
        if self.project != project { self.project = project }
        // What is being written is newer than what was read.
        let isWriting = context != saved
        saved = project.context
        if !isWriting { context = project.context }
    }

    private func adopt(_ states: [ConnectionState]) {
        let configs = states.map(\.config).filter(\.isEnabled)
        if connections != configs { connections = configs }
    }

    // MARK: What it is

    func rename(_ name: String) async throws {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, name != project?.name else { return }
        try await change { $0.name = name }
    }

    func setColor(_ hex: String) async throws { try await change { $0.colorHex = hex } }
    func setSymbol(_ symbol: String) async throws { try await change { $0.symbol = symbol } }

    func setArchived(_ isArchived: Bool) async throws { try await change { $0.isArchived = isArchived } }

    /// Its things stay in the app, without a project. What the assistant knew only about it does not.
    func delete() async throws {
        saving?.cancel()
        saved = context
        try await services.projects.delete(id: id)
        await desk.reload()
        notch.send(.open(.projects(project: nil)))
    }

    /// Shown at once and written behind, one change after the other: two of them read and written at the same time
    /// would undo each other. The rest of the project may have changed elsewhere, so it is read again.
    private func change(_ body: @escaping @MainActor (inout Project) -> Void) async throws {
        if var shown = project {
            body(&shown)
            project = shown
        }
        let previous = changing
        let task = Task {
            _ = await previous?.result
            try await write(body)
        }
        changing = task
        do { try await task.value } catch {
            await load()
            throw error
        }
    }

    private func write(_ body: @MainActor (inout Project) -> Void) async throws {
        guard var project = try await services.projects.project(id: id) else { return }
        body(&project)
        project.updatedAt = now()
        try await services.projects.save(project)
        adopt(project)
        await desk.reload()
    }

    // MARK: Context

    private func saveSoon() {
        saving?.cancel()
        saving = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { await self?.saveContext() }
        }
    }

    /// At once, such as when the page closes.
    func saveContext() async {
        saving?.cancel()
        let text = context
        guard text != saved else { return }
        do {
            try await change { $0.context = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text }
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
    }

    // MARK: Connections

    /// A switch for each connection. `nil` stands for all of them, also those that are added later.
    subscript(allows connection: UUID?) -> Bool {
        get { connection.map(isAllowed) ?? usesEveryConnection }
        set { Task { await allow(newValue, connection) } }
    }

    private func allow(_ isAllowed: Bool, _ connection: UUID?) async {
        do {
            if let connection { try await setAllowed(isAllowed, connection) } else { try await setUsesEveryConnection(isAllowed) }
        } catch {
            failure = error
        }
    }

    /// Also those that are added later.
    var usesEveryConnection: Bool { project?.connections == nil }

    var allowed: [ConnectionConfig] { connections.filter { isAllowed($0.id) } }

    func isAllowed(_ connection: UUID) -> Bool { project?.connections?.contains(connection) ?? true }

    func setAllowed(_ isAllowed: Bool, _ connection: UUID) async throws {
        let known = connections.map(\.id)
        try await change { project in
            var allowed = project.connections ?? known
            allowed.removeAll { $0 == connection }
            if isAllowed { allowed.append(connection) }
            project.connections = allowed
        }
    }

    func setUsesEveryConnection(_ isOn: Bool) async throws {
        let known = connections.map(\.id)
        try await change { $0.connections = isOn ? nil : known }
    }

    // MARK: What is in it

    func open(_ item: ProjectItem) {
        let route: NotchRoute = switch item.id {
        case .meeting(let id): .meetings(meeting: id)
        case .note(let id): .notes(note: id)
        case .conversation(let id): .assistant(conversation: id)
        }
        notch.send(.open(route))
    }

    /// - Returns: what brings it back.
    func move(_ item: ProjectItem, to project: UUID?) async throws -> () async throws -> Void {
        let gone = try await services.projects.move(item.id, to: project)
        return { [id, projects = services.projects] in try await projects.putBack(gone, in: id, from: project) }
    }

    /// A new conversation that belongs to the project, whatever is in use.
    func ask() { services.handoff.ask(AssistantDraft(context: AssistantContext(projectID: id)), in: notch) }

    func createNote() async throws {
        let note = Note(body: "", createdAt: now(), updatedAt: now(), projectID: id)
        try await services.notes.save(note)
        notch.write(in: .notes(note: note.id))
    }

    func showConnections() { notch.send(.open(.connections)) }
}
