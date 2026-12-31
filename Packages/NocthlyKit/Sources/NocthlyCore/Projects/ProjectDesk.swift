import Foundation
import Observation

/// The projects and the one in use, the same for every screen. New things go into the one in use.
@MainActor
@Observable
public final class ProjectDesk {
    /// Those that are not archived, by name.
    public private(set) var projects: [Project] = []
    public private(set) var archived: [Project] = []
    @ObservationIgnored private let repository: any ProjectsRepository
    @ObservationIgnored private var settings: SettingsStore?
    @ObservationIgnored private var task: Task<Void, Never>?
    private var currentID: UUID?

    public nonisolated init(_ repository: any ProjectsRepository) { self.repository = repository }

    deinit { task?.cancel() }

    /// Follows the projects and keeps the one in use for the next launch. Called once, by the shell.
    public func start(remembering settings: SettingsStore) {
        self.settings = settings
        currentID = settings.settings.projects.current
        task?.cancel()
        let changes = repository.changes()
        task = Task { [weak self] in
            await self?.reload()
            for await _ in changes { await self?.reload() }
        }
    }

    /// `nil` is everything. One that was archived or deleted meanwhile counts as everything too.
    public var current: Project? { currentID.flatMap { id in projects.first { $0.id == id } } }

    /// Whether there is anything to choose. Until then nothing about projects takes room on a screen.
    public var hasProjects: Bool { !projects.isEmpty }

    public func use(_ id: UUID?) {
        if currentID != id { currentID = id }
        if let settings, settings.settings.projects.current != id { settings.settings.projects.current = id }
    }

    /// Also an archived one, for something that belongs to it.
    public func project(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return projects.first { $0.id == id } ?? archived.first { $0.id == id }
    }

    /// Creates a project and starts using it. One with this name is just used, and brought back when it was archived.
    /// - Returns: `nil` for an empty name.
    @discardableResult
    public func create(named name: String) async throws -> Project? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let known = projects.first(where: { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            use(known.id)
            return known
        }
        if var known = archived.first(where: { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            known.isArchived = false
            known.updatedAt = Date()
            try await repository.save(known)
            await reload()
            use(known.id)
            return known
        }
        let project = Project.new(named: name, besides: projects + archived)
        try await repository.save(project)
        await reload()
        use(project.id)
        return project
    }

    public func reload() async {
        guard let all = try? await repository.projects() else { return }
        let active = all.filter { !$0.isArchived }, archived = all.filter(\.isArchived)
        if active != projects { projects = active }
        if archived != self.archived { self.archived = archived }
    }
}
