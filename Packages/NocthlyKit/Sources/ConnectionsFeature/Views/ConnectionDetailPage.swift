import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One connection: who it is, what the assistant may do with it, and things to try.
struct ConnectionDetailPage: View {
    let model: ConnectionsModel
    let state: ConnectionState
    let search: String
    @State private var open: Set<ToolAccess> = []
    @State private var cursor: String?

    /// - Parameters:
    ///   - search: from the header, only there when a connection has many tools.
    ///   - open: the groups whose tools are in sight.
    init(model: ConnectionsModel, state: ConnectionState, search: String = "", open: Set<ToolAccess> = []) {
        self.model = model
        self.state = state
        self.search = search
        _open = State(initialValue: open)
    }

    var body: some View {
        let groups = ToolPolicies.groups(state.tools, matching: search)
        ScrollViewReader { proxy in
            NScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ConnectionHeading(model: model, state: state)
                    Notice(model: model, state: state)
                    if !state.tools.isEmpty { tools(groups).padding(.top, NTheme.Space.l) }
                    if case .connected = state.status, search.isEmpty { Examples(model: model, state: state).padding(.top, NTheme.Space.xl) }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.top, NTheme.Space.s)
                .padding(.bottom, NTheme.Space.xl)
                .fitsPanel(model.notch)
            }
            .onChange(of: cursor) { _, item in if let item { proxy.scrollTo(item, anchor: nil) } }
        }
        .nAnimation(.control, value: open)
        .nAnimation(.control, value: state.status)
        // The field of the new name has them until it is done.
        .takesKeys(model.renaming == nil)
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in handle(press.key, groups) }
    }

    @ViewBuilder
    private func tools(_ groups: [ToolPolicies.Group]) -> some View {
        VStack(spacing: 0) {
            ForEach(groups) { group in
                if group.access != groups.first?.access { NDivider() }
                GroupRow(model: model, state: state, group: group, isOpen: isOpen(group), isSelected: cursor == group.access.rawValue, isFiltered: isSearching) {
                    toggle(group.access)
                }
                .id(group.access.rawValue)
                if isOpen(group) {
                    ToolList(model: model, state: state, group: group, cursor: cursor)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }
        .opacity(state.config.isEnabled ? 1 : 0.5)
        if groups.isEmpty {
            Text(L("Nada com esse nome", "Nothing with that name")).nText(.body, NTheme.textSecondary)
        } else if model.service(of: state.config) == nil {
            // Nobody but the server itself says what a tool does.
            Text(L("Quem diz o que cada ferramenta faz é o próprio servidor.", "The server itself says what each tool does."))
                .nText(.caption, NTheme.textSecondary).padding(.top, NTheme.Space.s)
        }
    }

    private var isSearching: Bool { !search.isEmpty }
    private func isOpen(_ group: ToolPolicies.Group) -> Bool { isSearching || open.contains(group.access) }
    private func toggle(_ access: ToolAccess) { if open.remove(access) == nil { open.insert(access) } }

    /// Up and down go through what is in sight, left and right change what it may do, and Return opens a group.
    private func handle(_ key: KeyEquivalent, _ groups: [ToolPolicies.Group]) -> KeyPress.Result {
        let items = groups.flatMap { [$0.access.rawValue] + (isOpen($0) ? $0.tools.map(\.name) : []) }
        guard !items.isEmpty else { return .ignored }
        if key == .upArrow || key == .downArrow {
            cursor = CursorMap([.init(items: items)]).next(from: cursor, key == .upArrow ? .up : .down)
            return .handled
        }
        if let group = groups.first(where: { $0.access.rawValue == cursor }) {
            if key == .return {
                toggle(group.access)
            } else if !isSearching {
                let now = model[policy: group.access, in: state.id] ?? .ask
                model[policy: group.access, in: state.id] = ToolPolicies.next(
                    after: now, by: key == .leftArrow ? -1 : 1, among: ToolPolicies.choices(for: group)
                )
            }
        } else if let tool = state.tools.first(where: { $0.name == cursor }), key != .return {
            model[tool: tool.name, in: state.id] = ToolPolicies.next(
                after: model[tool: tool.name, in: state.id], by: key == .leftArrow ? -1 : 1, among: ToolPolicies.choices(for: tool.access)
            )
        } else {
            return .ignored
        }
        return .handled
    }
}

// MARK: - Who

private struct ConnectionHeading: View {
    @Bindable var model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        HStack(spacing: NTheme.Space.l) {
            ConnectionLogo(model: model, config: state.config, size: 40).saturation(state.config.isEnabled ? 1 : 0)
            if model.renaming == state.id {
                RenameField(name: state.config.name) { model.finishRenaming(state.id, as: $0) }.transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.config.name).nText(.heading, NTheme.textPrimary).lineLimit(1).accessibilityAddTraits(.isHeader)
                    if let detail {
                        Text(detail).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle).nTooltip(detail)
                    }
                }
                .transition(.opacity)
            }
            Spacer(minLength: NTheme.Space.m)
            NToggle(label: L("Usar \(state.config.name)", "Use \(state.config.name)"), isOn: $model[isEnabled: state.id])
        }
        .frame(minHeight: 48)
        .nAnimation(.control, value: model.renaming)
    }

    /// Only what the name does not tell: the service of a renamed connection, or where another server is.
    private var detail: String? {
        guard let service = model.service(of: state.config) else { return ConnectionWords.destination(state.config.transport) }
        return state.config.name == service.name ? nil : service.name
    }
}

private struct RenameField: View {
    let onDone: @MainActor (String?) -> Void
    @State private var name: String
    @Environment(\.nHasKeyboard) private var hasKeyboard

    init(name: String, onDone: @escaping @MainActor (String?) -> Void) {
        _name = State(initialValue: name)
        self.onDone = onDone
    }

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            NTextField(L("Nome", "Name"), text: $name, size: .large, autofocus: true, onSubmit: submit)
                .frame(maxWidth: 280)
                .accessibilityLabel(L("Novo nome da conexão", "New name of the connection"))
            NIconButton("checkmark", label: L("Salvar nome", "Save name")) { onDone(name) }
            NIconButton("xmark", label: L("Cancelar", "Cancel")) { onDone(nil) }
        }
    }

    /// Return needs the keyboard. A field that loses the focus without it was not submitted by anyone.
    private func submit() { if hasKeyboard { onDone(name) } }
}

// MARK: - What is going on

/// Anything but a healthy connection, with one way out.
private struct Notice: View {
    let model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        switch state.status {
        case .connected:
            EmptyView()
        case .disconnected:
            // Off is off: the switch says it.
            if state.config.isEnabled { line(L("Desconectada", "Disconnected"), "bolt.slash") { button(L("Conectar", "Connect")) } }
        case .connecting:
            working(L("Conectando", "Connecting"))
        case .authorizing:
            working(L("Continue no navegador", "Continue in the browser"))
        case .failed(let message):
            failed(message)
        }
    }

    private func working(_ text: String) -> some View {
        HStack(spacing: NTheme.Space.m) {
            NSpinner(size: 14, color: NTheme.textSecondary).frame(width: 20)
            Text(text).nText(.body, NTheme.textPrimary).nShimmer()
            Spacer(minLength: NTheme.Space.s)
            NButton(L("Cancelar", "Cancel")) { model.stop(state.id) }
        }
        .modifier(NoticeFrame())
    }

    @ViewBuilder
    private func failed(_ message: String) -> some View {
        switch Trouble(message) {
        case .signIn:
            line(message, "person.crop.circle.badge.exclamationmark") { button(L("Entrar de novo", "Sign in again")) }
        case .key:
            line(message, "key") {
                NButton(L("Tentar de novo", "Try again"), kind: .ghost) { model.reconnect(state.id) }
                NButton(ConnectionWords.change(state.config.auth), kind: .primary) { model.edit(state) }
            }
        case .asksForKey:
            line(message, "key") { NButton(L("Usar uma chave", "Use a key"), kind: .primary) { model.edit(state, signIn: .key) } }
        case .needsClient:
            line(L("Este servidor pede um app seu para o login.", "This server asks for an app of yours to sign in."), "person.badge.key") {
                NButton(L("Informar o app", "Enter the app"), kind: .primary) { model.edit(state, signIn: .browser) }
            }
        case .offline:
            line(message, "wifi.slash") { button(L("Tentar de novo", "Try again")) }
        case .other:
            line(message, "exclamationmark.circle") { button(L("Tentar de novo", "Try again")) }
        }
    }

    private func button(_ title: String) -> some View { NButton(title, kind: .primary) { model.reconnect(state.id) } }

    private func line(_ text: String, _ symbol: String, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: symbol).font(NTheme.Fonts.symbol(15)).foregroundStyle(NTheme.warning).frame(width: 20).accessibilityHidden(true)
            Text(text).nText(.body, NTheme.textPrimary).lineLimit(6).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: NTheme.Space.s)
            actions()
        }
        .modifier(NoticeFrame())
    }
}

private struct NoticeFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.vertical, NTheme.Space.m)
            .frame(minHeight: 52)
            .overlay(alignment: .top) { NDivider() }
            .padding(.top, NTheme.Space.m)
            .transition(.opacity)
    }
}

// MARK: - What it may do

private struct GroupRow: View {
    @Bindable var model: ConnectionsModel
    let state: ConnectionState
    let group: ToolPolicies.Group
    let isOpen: Bool
    let isSelected: Bool
    let isFiltered: Bool
    let onToggle: @MainActor () -> Void
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        PlainRow(height: 44, isSelected: isSelected, action: onToggle) {
            HStack(spacing: NTheme.Space.m) {
                Image(systemName: ConnectionWords.symbol(group.access)).font(NTheme.Fonts.symbol(14)).foregroundStyle(NTheme.textSecondary)
                    .frame(width: 20)
                Text(ConnectionWords.group(group.access)).nText(.label, NTheme.textPrimary)
                Text(group.tools.count, format: .number).nText(.caption, NTheme.textTertiary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ConnectionWords.group(group.access) + ", " + ConnectionWords.tools(group.tools.count))
            .accessibilityHint(isOpen ? L("Esconde as ferramentas", "Hides the tools") : L("Mostra as ferramentas", "Shows the tools"))
            .accessibilityAddTraits(.isButton)
        } controls: { _ in
            if !isFiltered { choice }
            NIconButton("chevron.down", label: isOpen ? L("Esconder", "Hide") : L("Ver ferramentas", "Show tools"), action: onToggle)
                .rotationEffect(.degrees(isOpen ? -180 : 0))
                .padding(.trailing, -6)
        }
    }

    @ViewBuilder
    private var choice: some View {
        if policy == nil { Text(L("Misto", "Mixed")).nText(.caption, NTheme.textSecondary).transition(.opacity) }
        NSegmented(
            ToolPolicies.choices(for: group).map { NOption(ToolPolicy?.some($0), ConnectionWords.policy($0)) },
            selection: $model[policy: group.access, in: state.id],
            label: ConnectionWords.group(group.access)
        )
    }

    private var policy: ToolPolicy? { model[policy: group.access, in: state.id] }
}

/// The tools of a group. Only the ones that do not follow it say what they do.
private struct ToolList: View {
    let model: ConnectionsModel
    let state: ConnectionState
    let group: ToolPolicies.Group
    let cursor: String?

    var body: some View {
        let usual = ToolPolicies.usual(group.tools, in: state.config)
        LazyVStack(spacing: 0) {
            ForEach(group.tools) { tool in
                ToolRow(model: model, connection: state.id, tool: tool, usual: usual, isSelected: cursor == tool.name).id(tool.name)
            }
        }
        .padding(.leading, 20 + NTheme.Space.m)
        .padding(.bottom, NTheme.Space.s)
    }
}

private struct ToolRow: View {
    @Bindable var model: ConnectionsModel
    let connection: UUID
    let tool: ToolDescriptor
    let usual: ToolPolicy
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Text(revealed(tool.title)).nText(.body, NTheme.textSecondary).strikethrough(policy == .block, color: NTheme.textTertiary).lineLimit(1)
                .nTooltip(summary)
            Spacer(minLength: NTheme.Space.s)
            if isHovered || isSelected {
                NSegmented(
                    ToolPolicies.choices(for: tool.access).map { NOption($0, ConnectionWords.policy($0)) },
                    selection: $model[tool: tool.name, in: connection], label: tool.title
                )
                .transition(.opacity)
            } else if policy != usual {
                Text(ConnectionWords.policy(policy)).nText(.caption, NTheme.textPrimary).transition(.opacity)
            }
        }
        .frame(minHeight: 32)
        // Under the switches of the group, which have a button after them.
        .padding(.trailing, NTheme.minimumTarget - 6 + NTheme.Space.s)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tool.title)
        .accessibilityValue(ConnectionWords.policy(policy))
        .accessibilityHint(summary)
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1 : -1
            model[tool: tool.name, in: connection] = ToolPolicies.next(after: policy, by: step, among: ToolPolicies.choices(for: tool.access))
        }
    }

    private var policy: ToolPolicy { model[tool: tool.name, in: connection] }

    /// The first line of what the server says, which can be long.
    private var summary: String { revealed(String(tool.description.prefix(200).split(whereSeparator: \.isNewline).first ?? "")) }
}

// MARK: - Things to try

private struct Examples: View {
    let model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Experimente", "Try"))
            HStack(spacing: NTheme.Space.s) {
                ForEach(Array(model.examples(for: state).enumerated()), id: \.offset) { index, question in
                    NButton(question) { model.tryOut(question) }.staggeredAppear(index: index)
                }
            }
        }
    }
}

// MARK: - The rest

/// What is rarely done to a connection, with the questions that come before.
struct ConnectionMenu: View {
    @Bindable var model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: items)
            .nConfirm(
                isPresented: $model.isAsking, title: words.title, message: words.message, confirmTitle: words.confirm,
                isDestructive: true, onConfirm: { model.confirm(state.id) }
            )
    }

    private var items: [NMenuItem] {
        var items = [NMenuItem(L("Renomear", "Rename"), symbol: "pencil") { model.startRenaming(state.id) }]
        if state.config.isEnabled {
            items.append(NMenuItem(L("Reconectar", "Reconnect"), symbol: "arrow.clockwise") { model.reconnect(state.id) })
        }
        if model.canEdit(state.config) {
            let isService = model.service(of: state.config) != nil
            items.append(NMenuItem(
                isService ? ConnectionWords.change(state.config.auth) : L("Editar", "Edit"), symbol: isService ? "key" : "slider.horizontal.3"
            ) { model.edit(state) })
        }
        if let entry = model.service(of: state.config) {
            items.append(NMenuItem(L("Outra conta", "Another account"), symbol: "person.badge.plus") { model.open(entry) })
        }
        items.append(.separator)
        if let title = ConnectionWords.signOut(state.config.auth) {
            items.append(NMenuItem(title, symbol: "rectangle.portrait.and.arrow.right") { model.ask(.signOut) })
        }
        items.append(NMenuItem(L("Remover", "Remove"), symbol: "trash", isDestructive: true) { model.ask(.remove) })
        return items
    }

    private var words: (title: String, message: String, confirm: String) {
        let name = state.config.name
        return switch model.question {
        case .remove: (
            L("Remover \(name)?", "Remove \(name)?"),
            L("O Nocthly esquece o login e as suas escolhas.", "Nocthly forgets the sign-in and your choices."),
            L("Remover", "Remove")
        )
        case .signOut: (
            L("Sair de \(name)?", "Sign out of \(name)?"),
            L("A conexão fica desligada até você entrar de novo.", "The connection stays off until you sign in again."),
            ConnectionWords.signOut(state.config.auth) ?? L("Sair", "Sign out")
        )
        }
    }
}
