import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

private struct Shelf: ProjectsRepository {
    var all: [Project] = []
    func projects() async throws -> [Project] { all }
    func project(id: UUID) async throws -> Project? { all.first { $0.id == id } }
    func save(_ project: Project) async throws {}
    func delete(id: UUID) async throws {}
    func items(in projectID: UUID, limit: Int) async throws -> [ProjectItem] { [] }
    func assign(_ item: ProjectItemID, to projectID: UUID?) async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

@MainActor
struct ProjectMenuTests {
    private let aurora = Project(name: "Aurora"), old = Project(name: "Old", isArchived: true)

    private func desk(_ projects: [Project]) async -> ProjectDesk {
        let desk = ProjectDesk(Shelf(all: projects))
        await desk.reload()
        return desk
    }

    @Test func thereIsNoMenuWithoutProjects() async {
        #expect(NProject.menu(await desk([]), selected: nil) { _ in }.isEmpty)
        #expect(NProject.menu(await desk([old]), selected: nil) { _ in }.isEmpty)
    }

    @Test func movingSaysWhereItIsAndWhereItGoes() async throws {
        let moved = MutexBox<[UUID?]>([])
        let items = NProject.menu(await desk([aurora, old]), selected: nil) { id in moved.withLock { $0.append(id) } }
        #expect(items.map(\.isSelected) == [false, true, false])
        items.last?.action()
        #expect(moved.withLock { $0 } == [aurora.id])
    }

    @Test func whatIsInAnArchivedProjectStillSaysSo() async {
        let items = NProject.menu(await desk([aurora, old]), selected: old.id) { _ in }
        #expect(items.first(where: \.isSelected)?.title == "Old")
        #expect(NProject.menu(await desk([aurora]), selected: UUID()) { _ in }.first(where: \.isSelected)?.title == L("Nenhum", "None"))
    }

    @Test func havingNoProjectCanMeanEverything() async {
        let items = NProject.menu(await desk([aurora]), selected: nil, none: "Everything") { _ in }
        #expect(items.first(where: \.isSelected)?.title == "Everything")
    }

    @Test func theSwitcherLeadsToTheProjectsWhateverIsInUse() async {
        let desk = await desk([aurora]), notch = NotchModel()
        let switcher = NProjectSwitcher(desk, notch: notch)
        for (current, route) in [(nil, NotchRoute.projects(project: nil)), (aurora, .projects(project: aurora.id))] as [(Project?, NotchRoute)] {
            switcher.items(current).first { $0.symbol == "arrow.up.forward" }?.action()
            #expect(notch.state.route == route)
        }
    }

    @Test func anEmojiIsNotTakenForASymbol() {
        #expect(NProject.isSymbol("chart.bar") && !NProject.isSymbol("🏡") && !NProject.isSymbol(""))
    }
}
