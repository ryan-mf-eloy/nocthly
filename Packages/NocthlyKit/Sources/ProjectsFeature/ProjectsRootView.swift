import NocthlyCore
import NocthlyDesign
import Observation
import SwiftUI

/// All the projects, or the page of one.
public struct ProjectsRootView: View {
    @State private var session: ProjectsSession
    @State private var toast: NToastItem?

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(session: ProjectsSession(services: services, notch: notch))
    }

    init(session: ProjectsSession) { _session = State(initialValue: session) }

    public var body: some View {
        let page = session.page
        NScreen(session.notch, title: page == .all ? L("Projetos", "Projects") : nil, back: back(from: page)) {
            if case .project(let id) = page { ProjectActions(model: session.model(for: id), onFailure: report) }
        } content: {
            NPages(page, depth: page == .all ? 0 : 1) { page in
                switch page {
                case .all: ProjectListView(model: session.list, onFailure: report)
                case .project(let id):
                    ProjectPageView(model: session.model(for: id), onFailure: report) { toast = $0 }
                }
            }
        }
        .nToast($toast)
        // Home may have left the panel taller than this.
        .onAppear { session.notch.fitPanel(height: nil) }
    }

    private func back(from page: ProjectsSession.Page) -> NBack {
        switch page {
        case .all: NBack(L("Início", "Home")) { session.notch.send(.open(.home)) }
        case .project: NBack(L("Projetos", "Projects")) { session.notch.send(.open(.projects(project: nil))) }
        }
    }

    private func report(_ error: any Error) {
        toast = NToastItem(error.localizedDescription, symbol: "exclamationmark.triangle")
    }
}

/// The pages that were visited since the panel opened.
@Observable
final class ProjectsSession {
    enum Page: Hashable { case all, project(UUID) }

    let notch: NotchModel
    let list: ProjectListModel
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var models: [UUID: ProjectModel] = [:]
    @ObservationIgnored private var last = Page.all

    init(services: AppServices, notch: NotchModel, now: @escaping () -> Date = { Date() }) {
        self.services = services
        self.notch = notch
        self.now = now
        list = ProjectListModel(services: services, notch: notch, now: now)
    }

    /// While another screen takes its place, the one that leaves stays as it was.
    var page: Page {
        if case .projects(let id) = notch.state.route { last = id.map(Page.project) ?? .all }
        return last
    }

    func model(for id: UUID) -> ProjectModel {
        if let known = models[id] { return known }
        let model = ProjectModel(id, services: services, notch: notch, now: now)
        models[id] = model
        return model
    }
}

/// Whether the project is the one in use, and what is not done every day.
private struct ProjectActions: View {
    @Bindable var model: ProjectModel
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        if let project = model.project, model.phase != .missing {
            Group {
                if project.isArchived {
                    NButton(L("Restaurar", "Restore"), symbol: "arrow.uturn.backward", size: .small) { archive(false) }
                } else if model.isInUse {
                    Label(L("Em uso", "In use"), systemImage: "checkmark")
                        .nText(.caption, NTheme.textSecondary)
                        .padding(.trailing, NTheme.Space.xs)
                } else {
                    NButton(L("Usar", "Use"), size: .small) { model.desk.use(project.id) }
                }
            }
            .transition(.opacity)
            .nAnimation(.control, value: model.isInUse)
            .nAnimation(.control, value: project.isArchived)
            NMenu(icon: "ellipsis", label: L("Mais", "More"), items: items(project))
        }
    }

    private func items(_ project: Project) -> [NMenuItem] {
        var items: [NMenuItem] = []
        if model.isInUse {
            items.append(NMenuItem(L("Voltar a ver tudo", "Show everything again"), symbol: "square.stack") { model.desk.use(nil) })
        }
        if !project.isArchived {
            items.append(NMenuItem(L("Arquivar", "Archive"), symbol: "archivebox") { archive(true) })
        }
        items.append(NMenuItem(L("Apagar projeto", "Delete project"), symbol: "trash", isDestructive: true) { model.panel = .deletion })
        return items
    }

    private func archive(_ isArchived: Bool) {
        Task { do { try await model.setArchived(isArchived) } catch { onFailure(error) } }
    }
}
