import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What is connected and what can be, one tab each. A search looks at both.
struct ConnectionsListPage: View {
    @Bindable var model: ConnectionsModel
    @Namespace private var logos

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.isSearching { tabs.transition(.opacity) }
                    if model.states != nil { content }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.top, NTheme.Space.xs)
                .padding(.bottom, NTheme.Space.xl)
                .fitsPanel(model.notch)
            }
            .onChange(of: model.cursor) { _, item in if let item { proxy.scrollTo(item, anchor: nil) } }
            // Among many, the new one could be out of sight.
            .onChange(of: model.fresh) { old, new in
                guard let id = new.subtracting(old).first, let group = model.groups.first(where: { $0.accounts.contains { $0.id == id } })
                else { return }
                proxy.scrollTo(ListItem.service(group.id), anchor: nil)
            }
        }
        .nAnimation(.page, value: model.tab)
        .nAnimation(.page, value: model.groups.map(\.id))
        .nAnimation(.control, value: model.states?.map(\.id))
        .nAnimation(.control, value: model.opened)
        .nAnimation(.control, value: model.search)
        .nAnimation(.control, value: model.pasted)
        // The name being written has them until it is done.
        .takesKeys(model.renaming == nil)
        .task { await model.services.calendarDesk?.reload() }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in handle(press.key) }
        .background { pasteKey }
    }

    private var tabs: some View {
        NSegmented(
            [
                NOption(ConnectionsModel.Tab.connected, L("Conectadas", "Connected")),
                NOption(ConnectionsModel.Tab.add, L("Adicionar", "Add")),
            ],
            selection: $model.tab, label: L("Conexões", "Connections")
        )
        .padding(.bottom, NTheme.Space.s)
    }

    @ViewBuilder
    private var content: some View {
        let groups = model.shownGroups, offers = model.shownOffers, calendars = model.showsCalendars
        if model.isSearching {
            if !groups.isEmpty || calendars && model.hasCalendars { NSectionHeader(L("Conectadas", "Connected")).transition(.opacity) }
            if calendars, model.hasCalendars { calendarsRow }
            ConnectedList(model: model, groups: groups, logos: logos)
            if !offers.isEmpty || calendars && !model.hasCalendars {
                NSectionHeader(L("Adicionar", "Add")).padding(.top, groups.isEmpty ? 0 : NTheme.Space.l).transition(.opacity)
                if calendars, !model.hasCalendars { calendarsRow }
                CatalogGrid(model: model, offers: offers, logos: logos)
            }
            if groups.isEmpty, offers.isEmpty, !calendars { nothingFound }
        } else if model.tab == .connected {
            if groups.isEmpty, !calendars { nothingYet } else {
                OfflineNote(states: model.states ?? [])
                if calendars { calendarsRow }
                ConnectedList(model: model, groups: groups, logos: logos)
            }
        } else {
            PasteBox(model: model, logos: logos).transition(.opacity)
            if calendars { calendarsRow.padding(.top, NTheme.Space.xs) }
            CatalogGrid(model: model, offers: offers, logos: logos).padding(.top, NTheme.Space.m)
        }
    }

    private var calendarsRow: some View { CalendarsRow(model: model).id(ListItem.calendars).transition(.opacity) }

    private var nothingYet: some View {
        NEmptyState(L("Nada conectado ainda", "Nothing connected yet"), actionTitle: L("Adicionar", "Add")) { model.tab = .add }
            .frame(maxWidth: .infinity).padding(.vertical, NTheme.Space.xl).transition(.opacity)
    }

    /// Any other server can still be pasted.
    private var nothingFound: some View {
        NEmptyState(
            L("Nada com esse nome", "Nothing with that name"), symbol: "magnifyingglass",
            actionTitle: L("Colar o endereço de um servidor", "Paste the address of a server")
        ) {
            model.search = ""
            model.tab = .add
        }
        .frame(maxWidth: .infinity).padding(.vertical, NTheme.Space.xl).transition(.opacity)
    }

    /// What is pasted with nothing to receive it goes to the field that takes anything.
    @ViewBuilder
    private var pasteKey: some View {
        if model.tab == .connected || model.isSearching, !model.isFinding, model.renaming == nil {
            Button("") {
                model.search = ""
                model.tab = .add
                model.pasteFromClipboard()
            }
            .keyboardShortcut("v", modifiers: .command)
            .buttonStyle(.plain).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        switch key {
        case .upArrow: model.move(.up)
        case .downArrow: model.move(.down)
        case .leftArrow: model.move(.left)
        case .rightArrow: model.move(.right)
        default: return model.activate() ? .handled : .ignored
        }
        return .handled
    }
}

/// Said once, whatever is waiting for the internet.
private struct OfflineNote: View {
    let states: [ConnectionState]

    var body: some View {
        if states.contains(where: { ConnectionWords.trouble($0) == .offline }) {
            HStack(spacing: NTheme.Space.s) {
                Image(systemName: "wifi.slash").font(NTheme.Fonts.symbol(12)).accessibilityHidden(true)
                Text(L("Sem internet. As conexões voltam sozinhas.", "No internet. Connections come back by themselves.")).nText(.caption)
            }
            .foregroundStyle(NTheme.textSecondary)
            .frame(minHeight: 28)
            .transition(.opacity)
        }
    }
}

// MARK: - The field

private struct PasteBox: View {
    @Bindable var model: ConnectionsModel
    let logos: Namespace.ID
    @State private var isFocused = false
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: NTheme.Space.m - 2) {
                Image(systemName: "plus").font(NTheme.Fonts.symbol(13)).foregroundStyle(NTheme.textSecondary)
                    .frame(height: 18).accessibilityHidden(true)
                NTextArea(
                    L("Cole um link, um comando ou um JSON", "Paste a link, a command or JSON"), text: $model.paste, lines: 1...4,
                    style: .reading, isBordered: false, isFocused: $isFocused, onSubmit: { model.submitPaste() }
                )
                trailing.padding(.vertical, -5)
            }
            .padding(.vertical, 11)
            rule
            answer
        }
        // Coming back from the browser with a link, the field still has the focus. Only the keyboard went away and returned.
        .onChange(of: isLit) { _, isLit in if isLit { model.offerClipboard() } else { model.forgetOffer() } }
        .nAnimation(.control, value: isLit)
        .nAnimation(.control, value: model.offer)
        .background { pasteKey }
    }

    @ViewBuilder
    private var trailing: some View {
        if model.paste.isEmpty {
            PasteChip(model: model)
        } else {
            NIconButton("xmark", label: L("Limpar", "Clear")) { model.clearPaste() }.padding(.trailing, -8)
        }
    }

    /// With the keyboard on the list, pasting goes to the field too.
    @ViewBuilder
    private var pasteKey: some View {
        if !isFocused {
            Button("") { model.pasteFromClipboard() }
                .keyboardShortcut("v", modifiers: .command)
                .buttonStyle(.plain).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private var isLit: Bool { isFocused && hasKeyboard }

    private var rule: some View {
        NDivider().overlay(alignment: .leading) {
            Rectangle().fill(NTheme.textPrimary.opacity(0.7)).frame(height: 1).scaleEffect(x: isLit ? 1 : 0, anchor: .leading)
        }
    }

    @ViewBuilder
    private var answer: some View {
        switch model.pasted {
        case .nothing:
            EmptyView()
        case .unclear(let hint):
            Text(hint).nText(.caption, NTheme.textSecondary).lineLimit(2)
                .frame(minHeight: NTheme.Space.row).transition(.opacity)
        case .service, .address, .servers:
            Understood(model: model, logos: logos).transition(.opacity.combined(with: .offset(y: -6)))
        }
    }
}

/// What was pasted, by its logo and name, before one button connects it.
private struct Understood: View {
    @Bindable var model: ConnectionsModel
    let logos: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.m) {
                logo
                Text(ConnectionWords.name(model.pasted)).nText(.label, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                Text(detail).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: NTheme.Space.s)
                if offersKey {
                    NButton(L("Tenho uma chave", "I have a key"), kind: .ghost) { model.usesKey = true }
                }
                if offersAccount {
                    NButton(L("Adicionar conta", "Add account"), kind: .ghost) { model.addPastedAccount() }
                }
                NButton(title, kind: .primary) { model.submitPaste() }.disabled(lacksKey)
            }
            .frame(minHeight: 44)
            if model.usesKey, !model.hasKey {
                NSecureField(L("Cole a chave", "Paste the key"), text: $model.key, autofocus: true, onSubmit: { model.submitPaste() })
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
            if let warning { Caution(warning).padding(.bottom, NTheme.Space.xs) }
        }
        .nAnimation(.control, value: model.usesKey)
    }

    @ViewBuilder
    private var logo: some View {
        if case .servers(let found) = model.pasted, found.connections.count > 1 {
            HStack(spacing: 6) {
                ForEach(found.connections.prefix(4)) { ConnectionLogo(model: model, config: $0.config, size: 20) }
            }
        } else {
            ServiceIcon(id: service, name: ConnectionWords.name(model.pasted), size: 20).accessibilityHidden(true)
                .matchedGeometryEffect(id: model.pasteID.uuidString, in: logos)
        }
    }

    private var service: String? { if case .service(let entry) = model.pasted { entry.id } else { nil } }

    private var detail: String {
        if model.pastedMatch != nil { return L("já conectado", "already connected") }
        return switch model.pasted {
        case .nothing, .unclear, .service: ""
        case .address(let form): form.url.map { ConnectionWords.destination(.http(url: $0)) } ?? ""
        case .servers(let found):
            found.connections.count == 1
                ? ConnectionWords.destination(found.connections[0].config.transport)
                : found.connections.map { revealed($0.config.name) }.formatted(.list(type: .and).locale(AppLanguage.current.locale))
        }
    }

    private var title: String {
        if model.pastedMatch != nil { return L("Abrir", "Open") }
        if case .servers = model.pasted { return L("Continuar", "Continue") }
        return L("Conectar", "Connect")
    }

    private var offersKey: Bool {
        guard case .address = model.pasted else { return false }
        return !model.usesKey && model.pastedMatch == nil
    }

    /// A service that is connected already may be pasted to connect somebody else to it.
    private var offersAccount: Bool {
        guard case .service(let entry) = model.pasted else { return false }
        return model.pastedMatch != nil && model.takesAnother(entry)
    }

    private var lacksKey: Bool { model.usesKey && !model.hasKey && model.key.isEmpty && model.pastedMatch == nil }

    private var warning: String? {
        guard case .address(let form) = model.pasted, let url = form.url else { return nil }
        return ConnectionWords.warning(.http(url: url))
    }
}

// MARK: - What is connected

private struct ConnectedList: View {
    let model: ConnectionsModel
    let groups: [ServiceGroup]
    let logos: Namespace.ID

    var body: some View {
        VStack(spacing: 0) {
            ForEach(groups) { group in
                ServiceRow(model: model, group: group, logos: logos).id(ListItem.service(group.id)).transition(.opacity)
            }
        }
    }
}

/// A service, and in place its accounts. With only one of them the line leads to it, and opens with the arrow.
private struct ServiceRow: View {
    let model: ConnectionsModel
    let group: ServiceGroup
    let logos: Namespace.ID

    var body: some View {
        NExpandableRow(
            contents: L("contas de \(group.name)", "accounts of \(group.name)"), height: NTheme.Space.row, isOpen: isOpen,
            isSelected: model.cursor == .service(group.id), arrow: arrow, action: { model.press(group) }, onToggle: { model.toggle(group) }
        ) {
            HStack(spacing: NTheme.Space.m) {
                ServiceIcon(id: group.entry?.id, name: group.name, size: 20)
                    .matchedGeometryEffect(id: group.id, in: logos)
                    .saturation(isOff ? 0 : 1)
                Text(group.name).nText(.label, NTheme.textPrimary).lineLimit(1).layoutPriority(1)
                if let note { Text(note).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle) }
            }
            .opacity(isOff ? 0.5 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([group.name, note].compactMap(\.self).joined(separator: ", "))
            .accessibilityValue(spoken)
            .accessibilityAddTraits(.isButton)
        } controls: { _ in
            if !isOpen { summary }
        } content: {
            AccountList(model: model, group: group)
        }
        .nAnimation(.control, value: isOff)
    }

    private var isOpen: Bool { model.isOpen(group) }
    private var isOff: Bool { group.accounts.allSatisfy { !$0.config.isEnabled } }
    private var arrow: NDisclosure { !model.canOpen(group) ? .never : group.accounts.count > 1 ? .always : .whenActive }

    /// How many accounts, or the name the person gave to the only one.
    private var note: String? {
        guard let only = group.only else { return ConnectionWords.accounts(group.accounts.count) }
        return group.entry == nil || ServiceAccounts.isAutomatic(only.config.name, service: group.name) ? nil : only.config.name
    }

    /// One state for all of them, or the one that waits for the person, by name.
    @ViewBuilder
    private var summary: some View {
        let waiting = group.accounts.filter { model.needing.contains($0.id) }
        if let only = group.only {
            SignView(model: model, state: only)
        } else if waiting.count > 1 {
            Text(L("\(waiting.count) pedem atenção", "\(waiting.count) need attention")).nText(.caption, NTheme.warning).transition(.opacity)
        } else if let one = waiting.first ?? group.accounts.first(where: isUnsettled) {
            Text(model.names.label(of: one.id) ?? "").nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
            SignView(model: model, state: one)
        } else if let first = group.accounts.first(where: { $0.config.isEnabled }) ?? group.accounts.first {
            SignView(model: model, state: first)
        }
    }

    /// On its way, or stopped by the person.
    private func isUnsettled(_ state: ConnectionState) -> Bool {
        state.config.isEnabled && (state.status.isUnderWay || state.status == .disconnected || model.arrived.contains(state.id))
    }

    private var spoken: String {
        guard group.only == nil else { return group.accounts.first.map(ConnectionWords.status) ?? "" }
        return group.accounts.filter { model.needing.contains($0.id) }
            .map { [model.names.label(of: $0.id), ConnectionWords.status($0)].compactMap(\.self).joined(separator: ": ") }
            .joined(separator: ". ")
    }
}

private struct AccountList: View {
    let model: ConnectionsModel
    let group: ServiceGroup

    var body: some View {
        VStack(spacing: 0) {
            ForEach(group.accounts) { state in
                AccountRow(model: model, state: state, service: group.name, isAlone: group.accounts.count == 1)
                    .id(ListItem.account(state.id)).transition(.opacity)
            }
            if let entry = group.entry, model.takesAnother(entry) {
                NPlainRow(height: 34, isSelected: model.cursor == .another(group.id)) { model.open(entry) } label: {
                    HStack(spacing: NTheme.Space.s) {
                        Image(systemName: "plus").font(NTheme.Fonts.symbol(11)).accessibilityHidden(true)
                        Text(L("Adicionar conta", "Add account")).nText(.body)
                    }
                    .foregroundStyle(NTheme.textSecondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Adicionar conta de \(entry.name)", "Add account of \(entry.name)"))
                    .accessibilityAddTraits(.isButton)
                }
                .id(ListItem.another(group.id))
            }
        }
        // Under the name of the service.
        .padding(.leading, 20 + NTheme.Space.m)
        .padding(.bottom, NTheme.Space.s)
        .nAnimation(.control, value: group.accounts.map(\.id))
    }
}

/// Whose it is, how it is, and whether the assistant may use it.
private struct AccountRow: View {
    @Bindable var model: ConnectionsModel
    let state: ConnectionState
    let service: String
    let isAlone: Bool

    var body: some View {
        Group {
            if model.renaming == state.id {
                RenameField(name: "") { model.finishRenaming(state.id, as: $0) }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                row
            }
        }
        .transition(.opacity)
        .nAnimation(.control, value: model.renaming)
    }

    private var row: some View {
        NPlainRow(height: 34, isSelected: model.cursor == .account(state.id)) {
            model.go(to: .detail(state.id))
        } label: {
            HStack(spacing: NTheme.Space.s) {
                Text(name).nText(.body, NTheme.textPrimary).lineLimit(1).truncationMode(.middle)
                if let account = state.config.account, !name.hasPrefix(account) {
                    Text(account).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
                }
            }
            .opacity(state.config.isEnabled ? 1 : 0.5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, state.config.account.flatMap { name.hasPrefix($0) ? nil : $0 }].compactMap(\.self).joined(separator: ", "))
            .accessibilityValue(ConnectionWords.status(state))
            .accessibilityAddTraits(.isButton)
        } controls: { _ in
            if isNameless { NButton(L("Dar um nome", "Name it"), kind: .ghost, size: .small) { model.startRenaming(state.id) } }
            // The switch says that it is off.
            if state.config.isEnabled { SignView(model: model, state: state) }
            NToggle(label: L("Usar \(name)", "Use \(name)"), isOn: $model[isEnabled: state.id])
        }
    }

    private var name: String {
        if isAlone, state.config.account == nil, isAutomatic { return L("Sua conta", "Your account") }
        return model.names.label(of: state.id) ?? ServiceAccounts.label(of: state.config, service: service)
    }

    private var isAutomatic: Bool { ServiceAccounts.isAutomatic(state.config.name, service: service) }

    /// The service does not say whose it is, and there is another one to take it for.
    private var isNameless: Bool { !isAlone && state.config.account == nil && isAutomatic && state.status.isConnected }
}

/// The right end of a row: one state, or one thing to do.
private struct SignView: View {
    let model: ConnectionsModel
    let state: ConnectionState

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            switch sign {
            case .ready: NStatusDot(label: L("Conectada", "Connected"))
            case .arrived: NCheckmark(size: 13)
            case .off: word(L("desligada", "off"))
            case .working(let words):
                word(words)
                NSpinner(size: 12, color: NTheme.textSecondary)
                if state.status == .authorizing || isFresh {
                    NIconButton("xmark", label: L("Cancelar", "Cancel")) { model.stop(state.id) }.padding(.trailing, -8)
                }
            case .signIn:
                NStatusDot(NTheme.warning, label: L("Precisa de login", "Needs a sign-in"))
                fix(.signIn)
            case .idle: NButton(L("Conectar", "Connect"), size: .small) { model.reconnect(state.id) }
            case .offline:
                Image(systemName: "wifi.slash").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary)
                    .accessibilityLabel(L("Sem internet", "Offline"))
            case .problem(let trouble):
                Text(ConnectionWords.problem(trouble)).nText(.caption, NTheme.warning).lineLimit(1)
                fix(trouble)
            }
            // What never worked can be put away right here.
            if isFresh, !isWorking, sign != .arrived {
                NIconButton("xmark", label: L("Remover", "Remove")) { model.stop(state.id) }.padding(.trailing, -8)
            }
        }
        .fixedSize()
        .transition(.opacity)
        .id(kind)
        .nAnimation(.control, value: sign)
    }

    private var sign: RowSign {
        ConnectionWords.sign(state, hasArrived: model.arrived.contains(state.id), isFresh: isFresh)
    }

    private func word(_ text: String) -> some View { Text(text).nText(.caption, NTheme.textSecondary).lineLimit(1) }

    private func fix(_ trouble: Trouble) -> some View {
        NButton(ConnectionWords.fix(trouble, auth: state.config.auth), size: .small) { model.fix(state) }
    }

    private var isFresh: Bool { model.fresh.contains(state.id) }
    private var isWorking: Bool { if case .working = sign { true } else { false } }

    /// One sign fades into the next, but the words of the same one just change.
    private var kind: String { isWorking ? "working" : "\(sign)" }
}

// MARK: - The catalogue

struct CatalogGrid: View {
    let model: ConnectionsModel
    let offers: [CatalogEntry]
    let logos: Namespace.ID

    /// As few rows as the width allows, with about as many services in the last one as in the others.
    static func columns(_ count: Int) -> Int {
        let rows = (count + 7) / 8
        return rows < 2 ? max(count, 7) : (count + rows - 1) / rows
    }

    var body: some View {
        let columns = Self.columns(offers.count)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: NTheme.Space.xs) {
            ForEach(offers) { entry in
                ServiceCell(
                    model: model, entry: entry, size: columns < 7 ? 30 : 26, isConnected: !model.accounts(of: entry).isEmpty,
                    isSelected: model.cursor == .offer(entry.id), logos: logos
                )
                .id(ListItem.offer(entry.id))
                .transition(.opacity)
            }
        }
        // The cells have room around the logo; the first logo lines up with the names above.
        .padding(.horizontal, -NTheme.Space.m)
    }
}

private struct ServiceCell: View {
    let model: ConnectionsModel
    let entry: CatalogEntry
    let size: CGFloat
    let isConnected: Bool
    let isSelected: Bool
    let logos: Namespace.ID
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        Button { model.open(entry) } label: {
            VStack(spacing: NTheme.Space.s) {
                ServiceIcon(id: entry.id, name: entry.name, size: size)
                    // In a search the same logo is on the line of the service too, and only one of them can travel.
                    .matchedGeometryEffect(id: isConnected && model.isSearching ? "offer-\(entry.id)" : entry.id, in: logos)
                    .scaleEffect(isHovered && !reduceMotion ? 1.08 : 1)
                HStack(spacing: 5) {
                    Text(ConnectionWords.shortName(entry)).nText(.caption, isHovered || isSelected ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                    if isConnected { Circle().fill(NTheme.success).frame(width: 5, height: 5).transition(.scale) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, NTheme.Space.m)
            .background(NTheme.textPrimary.opacity(isSelected ? 0.1 : isHovered ? 0.07 : 0), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .focusRing(isFocused, in: shape)
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .nTooltip(isAnother ? L("Adicionar outra conta", "Add another account") : entry.summary.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(entry.summary.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(entry) }
    }

    private var isAnother: Bool { isConnected && model.takesAnother(entry) }

    private var label: String {
        if isAnother { return L("Adicionar outra conta de \(entry.name)", "Add another account of \(entry.name)") }
        return isConnected ? L("Abrir \(entry.name)", "Open \(entry.name)") : L("Conectar \(entry.name)", "Connect \(entry.name)")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}
