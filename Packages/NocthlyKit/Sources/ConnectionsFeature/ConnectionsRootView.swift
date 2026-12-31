import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The connections: what is connected, what can be, and everything about each one. Made for 720 × 480 points,
/// including the strip beside the camera housing.
public struct ConnectionsRootView: View {
    @State private var model: ConnectionsModel
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(model: ConnectionsModel(services: services, notch: notch, settings: settings))
    }

    init(model: ConnectionsModel) { _model = State(initialValue: model) }

    public var body: some View {
        VStack(spacing: NTheme.Space.s) {
            ConnectionsHeader(model: model)
            page
                .onDisappear { model.pageLeft() }
                .id(model.page)
                .transition(transition)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        // The shape of the panel takes 18 points at each side.
        .padding(.horizontal, 34)
        .nAnimation(.route, value: model.page)
        .onKeyPress(.escape) { model.goBack() ? .handled : .ignored }
        .onExitCommand(perform: model.page == .list ? nil : { model.goBack() })
        .nToast($model.toast)
        .task { await model.watch() }
    }

    @ViewBuilder
    private var page: some View {
        switch model.page {
        case .list: ConnectionsListPage(model: model)
        case .setup: if let setup = model.setup { SetupPage(model: model, setup: setup) }
        case .custom: CustomServerPage(model: model)
        case .importing: ImportPage(model: model, review: model.importReview)
        case .review: CommandReviewPage(model: model, connections: model.commands)
        case .detail(let id): if let state = model.state(id) { ConnectionDetailPage(model: model, state: state) }
        case .allowed: AllowedToolsPage(model: model)
        }
    }

    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let distance: CGFloat = model.isMovingBack ? -24 : 24
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: distance)), removal: .opacity.combined(with: .offset(x: -distance))
        )
    }
}

/// The row beside the camera housing: where you are at the left, what can be done at the right.
private struct ConnectionsHeader: View {
    let model: ConnectionsModel

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.notch.notchSize.width + NTheme.Space.l, height: 1)
            trailing.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(model.notch.notchSize.height, 32))
        .padding(.top, NTheme.Space.xs)
    }

    @ViewBuilder
    private var leading: some View {
        switch model.page {
        case .list:
            Text(L("Conexões", "Connections"))
                .font(NTheme.Fonts.title)
                .foregroundStyle(NTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
        default:
            NButton(backTitle, symbol: "chevron.left", size: .small) { model.goBack() }
                .accessibilityHint(L("Volta uma tela", "Goes back one screen"))
        }
    }

    private var backTitle: String {
        switch model.page {
        case .setup(_, _?), .custom(_?), .review: L("Voltar", "Back")
        case .importing where model.importReview != nil: L("Voltar", "Back")
        default: L("Conexões", "Connections")
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch model.page {
        case .list:
            NMenu(L("Outro servidor", "Other server"), symbol: "plus", items: [
                NMenuItem(L("Endereço na web", "Web address"), symbol: "globe") { model.openCustom(.web) },
                NMenuItem(L("Comando neste Mac", "Command on this Mac"), symbol: "terminal") { model.openCustom(.command) },
                .separator,
                NMenuItem(L("Colar configuração", "Paste a configuration"), symbol: "curlybraces") { model.openImport() },
            ], alignment: .trailing)
        case .detail(let id):
            if let state = model.state(id) { ConnectionActions(model: model, state: state) }
        default:
            EmptyView()
        }
    }
}
