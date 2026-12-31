import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is connected, and right below it what can be.
struct ConnectionsListPage: View {
    /// Everything the arrow keys go through.
    enum Item: Hashable {
        case connection(UUID)
        case allowed
        case service(String)
    }

    let model: ConnectionsModel
    @State private var cursor: Item?

    private static let columns = 3

    var body: some View {
        if let states = model.states {
            content(states)
        } else {
            NSpinner()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement()
                .accessibilityLabel(L("Carregando conexões", "Loading connections"))
        }
    }

    private func content(_ states: [ConnectionState]) -> some View {
        CursorScroll(cursor) {
            VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                if states.isEmpty { ConnectionsIntro().padding(.horizontal, .rowInset) } else { connected(states) }
                if !model.offered.isEmpty { services(isFirst: states.isEmpty).padding(.horizontal, .rowInset) }
            }
            .padding(.top, NTheme.Space.xs)
            .padding(.bottom, NTheme.Space.xxl)
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
            move(press.key, states)
            return .handled
        }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in open(states) }
    }

    // MARK: Connected

    private func connected(_ states: [ConnectionState]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(states.enumerated()), id: \.element.id) { index, state in
                ConnectionRow(model: model, state: state, isSelected: cursor == .connection(state.id))
                    .id(Item.connection(state.id))
                    .staggeredAppear(index: index)
            }
            if !model.allowedTools.isEmpty { allowed }
        }
    }

    private var allowed: some View {
        let count = model.allowedTools.count
        return NRow(
            count == 1 ? L("1 ferramenta sempre permitida", "1 tool always allowed")
                : L("\(count) ferramentas sempre permitidas", "\(count) tools always allowed"),
            subtitle: L("Você liberou nas conversas", "You allowed them in conversations"),
            isSelected: cursor == .allowed, action: { model.go(to: .allowed) },
            leading: {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 14))
                    .foregroundStyle(NTheme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(NTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
            },
            trailing: { Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
        )
        .id(Item.allowed)
    }

    // MARK: Services

    private func services(isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            if !isFirst { NSectionHeader(L("Adicionar", "Add")) }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: NTheme.Space.m), count: Self.columns),
                spacing: NTheme.Space.m
            ) {
                ForEach(Array(model.offered.enumerated()), id: \.element.id) { index, entry in
                    ServiceCard(entry: entry, isHighlighted: cursor == .service(entry.id)) { model.open(entry) }
                        .id(Item.service(entry.id))
                        .staggeredAppear(index: index)
                }
            }
        }
    }

    // MARK: Keyboard

    private func map(_ states: [ConnectionState]) -> CursorMap<Item> {
        CursorMap([
            .init(items: states.map { .connection($0.id) } + (model.allowedTools.isEmpty ? [] : [.allowed])),
            .init(items: model.offered.map { .service($0.id) }, columns: Self.columns),
        ])
    }

    private func move(_ key: KeyEquivalent, _ states: [ConnectionState]) {
        let direction: CursorMap<Item>.Direction = switch key {
        case .upArrow: .up
        case .leftArrow: .left
        case .rightArrow: .right
        default: .down
        }
        cursor = map(states).next(from: cursor, direction)
    }

    private func open(_ states: [ConnectionState]) -> KeyPress.Result {
        switch cursor {
        case .connection(let id): model.go(to: .detail(id))
        case .allowed: model.go(to: .allowed)
        case .service(let id):
            guard let entry = model.entry(id) else { return .ignored }
            model.open(entry)
        case nil: return .ignored
        }
        return .handled
    }
}

/// What this screen is for, while there is nothing on it.
private struct ConnectionsIntro: View {
    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            FaceView().frame(height: 30).foregroundStyle(NTheme.textPrimary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Traga seus serviços para cá", "Bring your services here"))
                    .font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                Text(L("O assistente consulta e age neles por você, e pergunta antes de mudar algo.",
                       "The assistant looks things up and acts for you, and asks before changing anything."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, NTheme.Space.s)
        .accessibilityElement(children: .combine)
    }
}

private struct ConnectionRow: View {
    let model: ConnectionsModel
    let state: ConnectionState
    let isSelected: Bool

    var body: some View {
        NRow(
            state.config.name, subtitle: ConnectionWords.status(state), isSelected: isSelected,
            action: { model.go(to: .detail(state.id)) },
            leading: { ServiceIcon(id: model.service(of: state.config)?.id, name: state.config.name, size: 30).accessibilityHidden(true) },
            trailing: {
                HStack(spacing: NTheme.Space.s) {
                    StatusSign(state: state)
                    Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                }
            },
            actions: {
                switch state.status {
                case .failed:
                    NButton(L("Tentar de novo", "Try again"), size: .small) { model.reconnect(state.id) }
                case .authorizing:
                    NButton(L("Cancelar", "Cancel"), size: .small) { model.stop(state.id) }
                default:
                    EmptyView()
                }
            }
        )
        .opacity(state.config.isEnabled ? 1 : 0.6)
    }
}

/// A service of the catalogue: what it brings and how one gets in.
private struct ServiceCard: View {
    let entry: CatalogEntry
    let isHighlighted: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.s) {
                    ServiceIcon(id: entry.id, name: entry.name, size: 26).accessibilityHidden(true)
                    Text(entry.name).font(NTheme.Fonts.label).foregroundStyle(NTheme.textPrimary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(entry.summary.text)
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textSecondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Label(ConnectionWords.signIn(entry), systemImage: symbol)
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(entry.signIn == .oneClick ? NTheme.accentText : NTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(NTheme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButtonStyle(isHighlighted: isHighlighted))
        .focusEffectDisabled()
        .accessibilityLabel("\(entry.name). \(entry.summary.text). \(ConnectionWords.signIn(entry))")
    }

    private var symbol: String {
        switch entry.signIn {
        case .oneClick: "bolt.fill"
        case .ownClient: "puzzlepiece.extension"
        case .token: "key"
        }
    }
}
