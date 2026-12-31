import Foundation
import Testing
@testable import NocthlyCore

@MainActor
struct ProjectDeskTests {
    static let launch = UUID(), client = UUID()
    private let repository = Shelf([Project(id: Self.launch, name: "Lançamento", symbol: "airplane", colorHex: Project.colors[0]), Project(id: Self.client, name: "Aurora", symbol: "globe", colorHex: Project.colors[1])])
    let settings = SettingsStore(fileURL: nil)

    private func desk() async -> ProjectDesk {
        let desk = ProjectDesk(repository)
        desk.start(remembering: settings)
        await desk.reload()
        return desk
    }

    @Test func remembersTheProjectInUse() async throws {
        let first = await desk()
        #expect(first.current == nil)
        first.use(Self.launch)
        #expect(first.current?.id == Self.launch)
        #expect(await desk().current?.id == Self.launch)
        first.use(nil)
        #expect(await desk().current == nil)
    }

    @Test func aProjectThatWasArchivedOrDeletedCountsAsEverything() async throws {
        let desk = await desk()
        desk.use(Self.launch)
        var project = try #require(desk.current)
        project.isArchived = true
        repository.save(project)
        await desk.reload()
        #expect(desk.current == nil)
        #expect(desk.archived.map(\.id) == [project.id])
        desk.use(Self.client)
        repository.delete(id: Self.client)
        await desk.reload()
        #expect(desk.current == nil)
        #expect(!desk.hasProjects)
    }

    @Test func aNewOneHasALookOfItsOwnAndIsInUse() async throws {
        let desk = await desk()
        let project = try #require(try await desk.create(named: "  Horizonte "))
        #expect(project.name == "Horizonte")
        #expect(desk.current?.id == project.id)
        #expect(!Project.colors.prefix(2).contains(project.colorHex))
        #expect(try await desk.create(named: "aurora")?.id == Self.client)
        #expect(desk.current?.id == Self.client)
        #expect(try await desk.create(named: "  ") == nil)
    }

    @Test func theNameOfAnArchivedOneBringsItBack() async throws {
        let desk = await desk()
        var project = try #require(desk.project(Self.launch))
        project.isArchived = true
        repository.save(project)
        await desk.reload()
        #expect(try await desk.create(named: "lancamento")?.id == Self.launch)
        #expect(desk.current?.id == Self.launch && desk.archived.isEmpty && desk.projects.count == 2)
    }
}

private final class Shelf: ProjectsRepository {
    private let all: MutexBox<[Project]>
    private let broadcaster = ChangeBroadcaster<Void>()

    init(_ projects: [Project]) { all = MutexBox(projects) }

    func projects() -> [Project] { all.withLock { $0 } }
    func project(id: UUID) -> Project? { projects().first { $0.id == id } }
    func save(_ project: Project) { all.withLock { $0 = $0.filter { $0.id != project.id } + [project] } }
    func delete(id: UUID) { all.withLock { $0.removeAll { $0.id == id } } }
    func items(in projectID: UUID, limit: Int) -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) {}
    func changes() -> AsyncStream<Void> { broadcaster.stream() }
}
