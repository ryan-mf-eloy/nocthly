import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import SwiftUI

public enum ProjectsScenes {
    public static func all() -> [SnapshotScene] {
        [
            scene("projects-list", ProjectSamples.services(), nil, inUse: ProjectSamples.auroraID),
            scene("projects-list-archived", ProjectSamples.services(), nil) { $0.list.showsArchived = true },
            scene("projects-list-naming", ProjectSamples.services(), nil, hasKeyboard: true) { $0.list.name = L("Mudança de casa", "Moving house") },
            scene("projects-list-keyboard", ProjectSamples.services(), nil, hasKeyboard: true),
            scene("projects-first", .demo(isEmpty: true), nil),
            scene("projects-first-keyboard", .demo(isEmpty: true), nil, hasKeyboard: true),
            // The empty name of a project over a written one, to compare where they stand.
            SnapshotScene("projects-name-keyboard", size: CGSize(width: 360, height: 100)) {
                VStack(alignment: .leading, spacing: NTheme.Space.s) {
                    EditableName(name: "", showsField: true) { _ in }
                    EditableName(name: L("Nome do projeto", "Project name")) { _ in }
                }
                .padding(NTheme.Space.l)
                .keyboardInFirstField()
                .nocthlyEnvironment()
            },
            scene("projects-list-error", ProjectSamples.broken(), nil),
            // The page of one.
            scene("projects-page", ProjectSamples.services(), ProjectSamples.auroraID, inUse: ProjectSamples.auroraID),
            scene("projects-page-notes", ProjectSamples.services(), ProjectSamples.auroraID) { $0.model(for: ProjectSamples.auroraID).kind = .note },
            scene("projects-page-empty", ProjectSamples.services(), ProjectSamples.homeID, inUse: ProjectSamples.homeID),
            scene("projects-page-long", ProjectSamples.services(), ProjectSamples.longID),
            scene("projects-page-archived", ProjectSamples.services(), ProjectSamples.oldID),
            scene("projects-palette", ProjectSamples.services(), ProjectSamples.auroraID) { $0.model(for: ProjectSamples.auroraID).panel = .palette },
            scene("projects-connections", ProjectSamples.services(), ProjectSamples.auroraID) {
                $0.model(for: ProjectSamples.auroraID).panel = .connections
            },
            scene("projects-connections-all", ProjectSamples.services(), ProjectSamples.homeID) {
                $0.model(for: ProjectSamples.homeID).panel = .connections
            },
            scene("projects-delete", ProjectSamples.services(), ProjectSamples.auroraID) { $0.model(for: ProjectSamples.auroraID).panel = .deletion },
            scene("projects-page-deleted", ProjectSamples.services(), UUID()),
        ]
    }

    private static func scene(
        _ name: String, _ services: AppServices, _ project: UUID?, inUse: UUID? = nil, hasKeyboard: Bool = false,
        prepare: @MainActor (ProjectsSession) -> Void = { _ in }
    ) -> SnapshotScene {
        let notch = NotchModel(), route = NotchRoute.projects(project: project)
        notch.send(.open(route))
        let desk = services.projectDesk
        desk.use(inUse)
        let session = ProjectsSession(services: services, notch: notch, now: { DemoData.now })
        prepare(session)
        return SnapshotScene(name, size: NotchLayout.size(for: route)) {
            ZStack {
                if hasKeyboard { ProjectsRootView(session: session).keyboardInFirstField() } else { ProjectsRootView(session: session) }
            }
            .environment(\.nHasKeyboard, hasKeyboard).nocthlyEnvironment()
                // The app does it when it opens.
                .task { await desk.reload() }
        }
    }
}

/// Situations the shared demo data does not cover.
enum ProjectSamples {
    static let auroraID = DemoData.clientProjectID
    static let homeID = UUID()
    static let longID = UUID()
    static let oldID = UUID()

    static var projects: [Project] {
        DemoData.projects.map { project in
            guard project.id == auroraID else { return project }
            var project = project
            project.context = L(
                "Marca de café em Santos. A Lia decide, o Caio aprova o orçamento. O site novo precisa estar no ar antes da feira de março.",
                "A coffee brand in Santos. Lia decides and Caio approves the budget. The new site has to be up before the fair in March."
            )
            project.connections = [DemoData.notionID, DemoData.slackID]
            return project
        } + [
            Project(id: homeID, name: L("Reforma", "Renovation"), symbol: "🏡", colorHex: Project.colors[3], createdAt: DemoData.now, updatedAt: DemoData.now),
            Project(
                id: longID, name: L("Pesquisa com pessoas que usam o app no trabalho e em casa", "Research with people who use the app at work and at home"),
                symbol: "graduationcap", colorHex: Project.colors[6],
                context: String(repeating: L("Cada entrevista dura quarenta minutos e tem duas pessoas. ", "Each interview takes forty minutes and has two people. "), count: 12),
                connections: [], createdAt: DemoData.now, updatedAt: DemoData.now
            ),
            Project(
                id: oldID, name: L("Mudança de escritório", "Office move"), symbol: "hammer", colorHex: Project.colors[2], isArchived: true,
                createdAt: DemoData.now.addingTimeInterval(-9_000_000), updatedAt: DemoData.now.addingTimeInterval(-5_000_000)
            ),
        ]
    }

    static func services() -> AppServices {
        let day: TimeInterval = 86_400
        func note(_ title: String, _ age: TimeInterval, in project: UUID) -> Note {
            Note(body: "# \(title)", updatedAt: DemoData.now.addingTimeInterval(-age), projectID: project)
        }
        func meeting(_ title: String, _ age: TimeInterval, in project: UUID) -> MeetingRecord {
            let start = DemoData.now.addingTimeInterval(-age)
            return MeetingRecord(meeting: Meeting(title: title, appName: "Zoom", startedAt: start, endedAt: start.addingTimeInterval(1800), projectID: project))
        }
        let notes = DemoNotes([
            note(L("Textos da página inicial", "Home page copy"), 2_400, in: auroraID),
            note(L("Fotos que faltam", "Missing photos"), day * 1.1, in: auroraID),
            note(L("Perguntas para a Lia", "Questions for Lia"), day * 4, in: auroraID),
            note(L("Proposta e prazos", "Proposal and dates"), day * 24, in: auroraID),
            note(L("Plano de lançamento", "Launch plan"), day * 2, in: DemoData.launchProjectID),
            note(
                L("Roteiro das entrevistas com as perguntas de abertura e o que evitar", "Interview script with the opening questions and what to avoid"),
                day * 3, in: longID
            ),
            note(L("Plantas e medidas", "Floor plans and sizes"), day * 80, in: oldID),
        ])
        let meetings = DemoMeetings([
            meeting(L("Semanal com a Aurora", "Aurora weekly"), 5_400, in: auroraID), meeting(L("Escolha das fotos", "Picking the photos"), day * 3, in: auroraID),
            meeting(L("Semanal com a Aurora", "Aurora weekly"), day * 7, in: auroraID), meeting(L("Primeira conversa", "First call"), day * 26, in: auroraID),
            meeting(L("Revisão de lançamento", "Launch review"), day, in: DemoData.launchProjectID),
        ])
        let conversations = DemoConversations(isEmpty: true)
        for (title, age, project) in [
            (L("Resumo para o Caio antes do orçamento", "Summary for Caio before the budget"), 600, auroraID),
            (L("Ideias de nome para a linha nova", "Name ideas for the new line"), day * 2.2, auroraID),
            (L("O que falta para quinta", "What is left for Thursday"), day * 1.2, DemoData.launchProjectID),
        ] {
            conversations.save(Conversation(title: title, updatedAt: DemoData.now.addingTimeInterval(-age), projectID: project))
        }
        return services(DemoProjects(projects, notes: notes, conversations: conversations, meetings: meetings), notes, conversations, meetings)
    }

    static func broken() -> AppServices {
        services(BrokenProjects(), DemoNotes([]), DemoConversations(isEmpty: true), DemoMeetings([]))
    }

    private static func services(
        _ projects: any ProjectsRepository, _ notes: DemoNotes, _ conversations: DemoConversations, _ meetings: DemoMeetings
    ) -> AppServices {
        var services = AppServices.demo()
        services.notes = notes
        services.conversations = conversations
        services.meetings = meetings
        services.projects = projects
        services.projectDesk = ProjectDesk(projects)
        return services
    }
}

private struct Broken: LocalizedError {
    var errorDescription: String? { L("O arquivo não pôde ser lido.", "The file could not be read.") }
}

private struct BrokenProjects: ProjectsRepository {
    func projects() throws -> [Project] { throw Broken() }
    func project(id: UUID) throws -> Project? { throw Broken() }
    func save(_ project: Project) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func items(in projectID: UUID, limit: Int) throws -> [ProjectItem] { throw Broken() }
    func assign(_ item: ProjectItemID, to projectID: UUID?) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
