import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One connection: how it is, and what each of its tools may do.
struct ConnectionDetailPage: View {
    let model: ConnectionsModel
    let state: ConnectionState
    @State private var search = ""
    @State private var isSearching = false
    @State private var cursor: String?

    private static let searchFrom = 9

    var body: some View {
        let groups = model.groups(state, matching: search)
        CursorScroll(cursor) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ConnectionSummary(model: model, state: state).padding(.horizontal, .rowInset)
                if !state.tools.isEmpty {
                    toolsHeader.padding(.horizontal, .rowInset).padding(.top, NTheme.Space.xl).padding(.bottom, NTheme.Space.l)
                    ForEach(groups) { group in rows(of: group) }
                    if groups.isEmpty {
                        Text(L("Nenhuma ferramenta com esse nome.", "No tool with that name."))
                            .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).padding(.horizontal, .rowInset)
                    }
                }
            }
            .padding(.top, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.xxl)
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in handle(press.key, groups) }
    }

    /// Rows of the lazy stack itself, so the arrow keys can scroll to one that was not drawn yet.
    @ViewBuilder
    private func rows(of group: ToolPolicies.Group) -> some View {
        ToolGroupHeader(group: group) { model.choose($0, for: group.tools, in: state.id) }
            .padding(.horizontal, .rowInset)
            .padding(.bottom, NTheme.Space.xs)
        ForEach(group.tools) { tool in
            ToolRow(tool: tool, policy: model.policy(tool, in: state.config), isSelected: cursor == tool.name) {
                model.choose($0, for: [tool], in: state.id)
            }
            .padding(.bottom, tool.id == group.tools.last?.id ? NTheme.Space.l : 0)
            .id(tool.name)
        }
    }

    private var toolsHeader: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.l) {
                Text(ConnectionWords.tools(state.tools.count))
                    .font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if state.tools.count >= Self.searchFrom {
                    NSearchField(L("Buscar ferramenta", "Search tools"), text: $search, isFocused: $isSearching).frame(width: 220)
                }
            }
            Text(ConnectionWords.explanation(isKnownService: model.service(of: state.config) != nil))
                .font(NTheme.Fonts.caption)
                .foregroundStyle(NTheme.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Up and down go through the tools, left and right change what the tool may do.
    private func handle(_ key: KeyEquivalent, _ groups: [ToolPolicies.Group]) -> KeyPress.Result {
        let tools = groups.flatMap(\.tools)
        guard !tools.isEmpty else { return .ignored }
        switch key {
        case .upArrow, .downArrow:
            cursor = CursorMap([.init(items: tools.map(\.name))]).next(from: cursor, key == .upArrow ? .up : .down)
        default:
            // In the search field these move through the text.
            guard !isSearching, let tool = tools.first(where: { $0.name == cursor }) else { return .ignored }
            let policy = ToolPolicies.next(
                after: model.policy(tool, in: state.config), by: key == .leftArrow ? -1 : 1, for: tool.access
            )
            model.choose(policy, for: [tool], in: state.id)
        }
        return .handled
    }
}

// MARK: - Summary

private struct ConnectionSummary: View {
    let model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NCard(tint: ServiceIcon.tint(id: service, name: state.config.name).opacity(0.7)) {
                HStack(spacing: NTheme.Space.l) {
                    ServiceIcon(id: service, name: state.config.name, size: 40).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.config.name)
                            .font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 6) {
                            StatusSign(state: state)
                            Text(status).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                                .contentTransition(.opacity)
                        }
                        Text(ConnectionWords.destination(state.config.transport))
                            .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: NTheme.Space.s)
                    NToggle(
                        label: L("Usar \(state.config.name)", "Use \(state.config.name)"),
                        isOn: Binding(get: { state.config.isEnabled }, set: { @MainActor [model, id = state.id] isOn in model.setEnabled(isOn, id) })
                    )
                }
            }
            notice
        }
        .nAnimation(.control, value: state.status)
    }

    private var service: String? { model.service(of: state.config)?.id }

    /// The error itself goes below, where it fits.
    private var status: String {
        if case .failed = state.status { return L("Com um problema", "Something is wrong") }
        return ConnectionWords.status(state)
    }

    @ViewBuilder
    private var notice: some View {
        switch state.status {
        case .failed(let message):
            NBanner(
                L("Não deu para conectar", "Could not connect"), message: message, kind: .danger,
                actionTitle: L("Tentar de novo", "Try again")
            ) { model.reconnect(state.id) }
        case .authorizing:
            NBanner(
                L("Continue no navegador", "Continue in the browser"),
                message: L("Entre na sua conta e autorize o Nocthly.", "Sign in and authorize Nocthly."),
                actionTitle: L("Cancelar", "Cancel")
            ) { model.stop(state.id) }
        case .disconnected where state.config.isEnabled:
            NBanner(L("Desconectada", "Disconnected"), actionTitle: L("Conectar", "Connect")) { model.reconnect(state.id) }
        case .disconnected:
            Text(L("Ligue para o assistente voltar a usar esta conexão.", "Turn it on for the assistant to use this connection again."))
                .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
        case .connecting, .connected:
            EmptyView()
        }
    }
}

// MARK: - Tools

private struct ToolGroupHeader: View {
    let group: ToolPolicies.Group
    let onChoose: @MainActor (ToolPolicy) -> Void

    var body: some View {
        NSectionHeader(ConnectionWords.group(group.access) + " · \(group.tools.count)") {
            if group.tools.count > 1 {
                NMenu(
                    icon: "ellipsis", label: L("Todas: \(ConnectionWords.group(group.access))", "All: \(ConnectionWords.group(group.access))"),
                    items: items
                )
            }
        }
    }

    /// Allowing every change at once is not offered: it is too easy to regret.
    private var items: [NMenuItem] {
        var items = [NMenuItem(L("Perguntar em todas", "Ask for all"), symbol: "hand.raised") { onChoose(.ask) }]
        if group.access == .read {
            items.append(NMenuItem(L("Permitir todas", "Allow all"), symbol: "checkmark") { onChoose(.allow) })
        }
        items.append(NMenuItem(L("Bloquear todas", "Block all"), symbol: "nosign") { onChoose(.block) })
        return items
    }
}

private struct ToolRow: View {
    let tool: ToolDescriptor
    let policy: ToolPolicy
    let isSelected: Bool
    let onChoose: @MainActor (ToolPolicy) -> Void

    var body: some View {
        NRow(revealed(tool.title), subtitle: summary, isSelected: isSelected, trailing: {
            NMenu(items, label: L("O que \(tool.title) pode fazer", "What \(tool.title) may do"), alignment: .trailing) { isOpen in
                HStack(spacing: 6) {
                    Text(ConnectionWords.policy(policy)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).opacity(0.7)
                }
                .font(NTheme.Fonts.caption)
                .foregroundStyle(color)
                .padding(.horizontal, 10)
                .frame(minHeight: NTheme.minimumTarget)
                .background(isOpen ? NTheme.surfaceActive : .clear, in: Capsule())
            }
            .accessibilityValue(ConnectionWords.policy(policy))
        })
        .opacity(policy == .block ? 0.6 : 1)
    }

    /// The first line of what the server says, which can be long.
    private var summary: String {
        revealed(String(tool.description.prefix(300).split(whereSeparator: \.isNewline).first ?? ""))
    }

    private var color: Color {
        switch policy {
        case .allow: NTheme.success
        case .ask: NTheme.textPrimary.opacity(0.8)
        case .block: NTheme.danger
        }
    }

    private var items: [NMenuItem] {
        ToolPolicies.choices(for: tool.access).map { choice in
            NMenuItem(ConnectionWords.policy(choice), detail: detail(choice), isSelected: choice == policy) { onChoose(choice) }
        }
    }

    private func detail(_ choice: ToolPolicy) -> String {
        switch choice {
        case .ask: L("Você aprova cada vez", "You approve each time")
        case .allow: L("Roda sem perguntar", "Runs without asking")
        case .block: L("O assistente não vê", "The assistant cannot see it")
        }
    }
}

// MARK: - Actions

/// The rest of what can be done to a connection, with the questions that come before.
struct ConnectionActions: View {
    @Bindable var model: ConnectionsModel
    let state: ConnectionState
    @State private var isRenaming = false

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            if isRenaming {
                RenameField(name: state.config.name) { name in
                    if let name { model.rename(state.id, to: name) }
                    isRenaming = false
                }
                .transition(.opacity)
            }
            NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: items, width: 220)
        }
        .nAnimation(.control, value: isRenaming)
        .nConfirm(
            isPresented: $model.isAsking, title: words.title, message: words.message, confirmTitle: words.confirm,
            isDestructive: true, onConfirm: { model.confirm(state.id) }
        )
    }

    private var items: [NMenuItem] {
        var items = [NMenuItem(L("Renomear", "Rename"), symbol: "pencil") { isRenaming = true }]
        if model.canEdit(state.config) {
            items.append(NMenuItem(L("Editar conexão", "Edit connection"), symbol: "slider.horizontal.3") { model.edit(state) })
        }
        if let entry = model.service(of: state.config) {
            items.append(NMenuItem(L("Adicionar outra conta", "Add another account"), symbol: "person.badge.plus") { model.open(entry) })
        }
        items.append(.separator)
        if let title = ConnectionWords.signOut(state.config.auth) {
            items.append(NMenuItem(title, symbol: "rectangle.portrait.and.arrow.right") { model.ask(.signOut) })
        }
        items.append(NMenuItem(L("Remover conexão", "Remove connection"), symbol: "trash", isDestructive: true) { model.ask(.remove) })
        return items
    }

    private var words: (title: String, message: String, confirm: String) {
        let name = state.config.name
        return switch model.question {
        case .remove: (
            L("Remover \(name)?", "Remove \(name)?"),
            L("O Nocthly esquece o login e as escolhas das ferramentas. Nada muda no serviço.",
              "Nocthly forgets the sign-in and what you chose for each tool. Nothing changes in the service."),
            L("Remover", "Remove")
        )
        case .signOut: (
            L("Sair de \(name)?", "Sign out of \(name)?"),
            L("A conexão fica desligada. Para voltar, ligue e entre de novo.",
              "The connection stays off. To go back, turn it on and sign in again."),
            ConnectionWords.signOut(state.config.auth) ?? L("Sair", "Sign out")
        )
        }
    }
}

private struct RenameField: View {
    let onDone: @MainActor (String?) -> Void
    @State private var name: String

    init(name: String, onDone: @escaping @MainActor (String?) -> Void) {
        _name = State(initialValue: name)
        self.onDone = onDone
    }

    var body: some View {
        NTextField(L("Nome", "Name"), text: $name, autofocus: true, onSubmit: { onDone(name) })
            .frame(width: 170)
            .onKeyPress(.escape) {
                onDone(nil)
                return .handled
            }
            .onExitCommand { onDone(nil) }
            .accessibilityLabel(L("Novo nome da conexão", "New name of the connection"))
    }
}
