import Foundation
import NocthlyCore
import Observation

/// Every project, what is in each of them, and the name of the next one while it is typed.
@Observable
final class ProjectListModel {
    enum Phase: Equatable { case loading, loaded, failed }

    private(set) var phase = Phase.loading
    /// By project. One that is missing was not read yet.
    private(set) var glances: [UUID: ProjectGlance] = [:]
    private(set) var isCreating = false
    var name = ""
    var showsArchived = false

    let desk: ProjectDesk
    let notch: NotchModel
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let now: () -> Date

    init(services: AppServices, notch: NotchModel, now: @escaping () -> Date = { Date() }) {
        self.services = services
        self.notch = notch
        self.now = now
        desk = services.projectDesk
    }

    /// Nothing was ever created, so the screen says what a project is.
    var isFirst: Bool { phase == .loaded && desk.projects.isEmpty && desk.archived.isEmpty }

    /// The sign the project being typed is going to have.
    var next: Project { Project.new(named: name, besides: desk.projects + desk.archived) }

    var canCreate: Bool { !name.allSatisfy(\.isWhitespace) && !isCreating }

    /// Runs while the page is open.
    func follow() async {
        await services.followProjects { await self.load() }
    }

    func load() async {
        do {
            let all = try await services.projects.projects()
            await desk.reload()
            for project in all {
                let glance = ProjectGlance(try await services.projects.items(in: project.id, limit: .max))
                if glances[project.id] != glance { glances[project.id] = glance }
            }
            phase = .loaded
        } catch {
            if !Task.isCancelled, phase != .loaded { phase = .failed }
        }
    }

    /// Creates what was typed, starts using it and opens its page.
    func create() async throws {
        guard canCreate else { return }
        try await create(named: name, symbol: nil)
        name = ""
        notch.returnKeyboard()
    }

    /// - Parameter symbol: another one than the first of the list.
    func create(named name: String, symbol: String?) async throws {
        guard !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The name of one that was put away brings it back, instead of making a second one.
        if let known = desk.archived.first(where: { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            try await restore(known)
            desk.use(known.id)
            return open(known.id)
        }
        guard var project = try await desk.create(named: name) else { return }
        if let symbol {
            project.symbol = symbol
            try await services.projects.save(project)
            await desk.reload()
        }
        open(project.id)
    }

    func restore(_ project: Project) async throws {
        guard var project = try await services.projects.project(id: project.id) else { return }
        project.isArchived = false
        project.updatedAt = now()
        try await services.projects.save(project)
        await desk.reload()
    }

    func open(_ id: UUID) { notch.send(.open(.projects(project: id))) }
}

extension AppServices {
    /// Reads now and at every change of a project or of something that can be in one, until the task is cancelled.
    func followProjects(_ load: @escaping @MainActor () async -> Void) async {
        // First, so a change made during the first reading is not missed.
        let sources = [projects.changes(), notes.changes(), meetings.changes(), conversations.changes()]
        await load()
        await withDiscardingTaskGroup { group in
            for changes in sources {
                group.addTask { for await _ in changes { await load() } }
            }
        }
    }
}
