import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The connections: what is connected, what can be, and everything about each one.
public struct ConnectionsRootView: View {
    @State private var model: ConnectionsModel
    @State private var search = ""
    /// For the scenes: the groups of tools that are open.
    private let open: Set<ToolAccess>

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: ConnectionsModel(services: services, notch: notch, settings: settings))
    }

    init(model: ConnectionsModel, open: Set<ToolAccess> = []) {
        _model = State(initialValue: model)
        self.open = open
    }

    public var body: some View {
        NScreen(model.notch, title: title, back: back) {
            actions
        } content: {
            NPages(model.page, depth: model.page.depth) { page in
                content(page).onDisappear { model.pageLeft() }
            }
        }
        .onChange(of: model.page) { search = "" }
        .nToast($model.toast)
        .task { await model.watch() }
    }

    private var title: String? {
        switch model.page {
        case .list: L("Conexões", "Connections")
        case .calendars: L("Agendas", "Calendars")
        case .detail, .setup, .server, .review: nil
        }
    }

    private var back: NBack? { model.back.map { NBack($0) { model.goBack() } } }

    @ViewBuilder
    private func content(_ page: ConnectionsModel.Page) -> some View {
        switch page {
        case .list: ConnectionsListPage(model: model)
        case .calendars: if let desk = model.services.calendarDesk { CalendarsPage(model: model, desk: desk) }
        case .detail(let id):
            if let state = model.state(id) { ConnectionDetailPage(model: model, state: state, search: search, open: open) }
        case .setup: if let setup = model.setup { SetupPage(model: model, setup: setup) }
        case .server: ServerPage(model: model)
        case .review: if let review = model.review { ReviewPage(model: model, review: review) }
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch model.page {
        case .detail(let id):
            if let state = model.state(id) {
                if state.tools.count >= Self.searchFrom {
                    NSearchField(L("Buscar ferramenta", "Search tools"), text: $search, collapses: true)
                }
                ConnectionMenu(model: model, state: state)
            }
        case .setup(let service, _):
            if let entry = model.entry(service) {
                NIconButton("questionmark.circle", label: L("Instruções do serviço", "The service's instructions")) {
                    model.services.system.open(entry.helpURL)
                }
            }
        case .list:
            if model.states?.isEmpty == false || model.isSearching {
                NSearchField(
                    L("Buscar serviço", "Search services"), text: $model.search, collapses: true, isFocused: $model.isFinding,
                    onMove: { model.move($0 < 0 ? .up : .down) }, onSubmit: { model.activate() }
                )
            }
        case .calendars, .server, .review:
            EmptyView()
        }
    }

    private static let searchFrom = 12
}
