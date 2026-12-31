import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The field that takes anything, what is connected, and what else can be.
struct ConnectionsListPage: View {
    let model: ConnectionsModel
    @State private var cursor: ListItem?
    @Namespace private var logos

    var body: some View {
        ScrollViewReader { proxy in
            NScroll {
                VStack(alignment: .leading, spacing: 0) {
                    PasteBox(model: model, logos: logos)
                    rows
                    CalendarsRow(model: model)
                    if model.states != nil { CatalogGrid(model: model, logos: logos, cursor: cursor) }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.top, NTheme.Space.xs)
                .padding(.bottom, NTheme.Space.xl)
                .fitsPanel(model.notch)
            }
            .onChange(of: cursor) { _, item in if let item { proxy.scrollTo(item, anchor: nil) } }
        }
        .nAnimation(.page, value: model.states?.map(\.id))
        .nAnimation(.control, value: model.pasted)
        .takesKeys()
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return]) { press in handle(press.key) }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.states ?? []) { state in
                ConnectionRow(model: model, state: state, isSelected: cursor == .connection(state.id), logos: logos)
                    .id(ListItem.connection(state.id))
                    .transition(.opacity)
            }
        }
        .padding(.top, model.states?.isEmpty == false ? NTheme.Space.s : 0)
    }

    private func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        let map = CursorMap([
            .init(items: (model.states ?? []).map { ListItem.connection($0.id) }),
            .init(items: model.offered.map { .service($0.id) }, columns: CatalogGrid.columns(model.offered.count)),
        ])
        switch key {
        case .upArrow: cursor = map.next(from: cursor, .up)
        case .downArrow: cursor = map.next(from: cursor, .down)
        case .leftArrow: cursor = map.next(from: cursor, .left)
        case .rightArrow: cursor = map.next(from: cursor, .right)
        default:
            switch cursor {
            case .connection(let id): model.go(to: .detail(id))
            case .service(let id): if let entry = model.entry(id) { model.open(entry) }
            case nil: return .ignored
            }
        }
        return .handled
    }
}

enum ListItem: Hashable {
    case connection(UUID)
    case service(String)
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

    private var lacksKey: Bool { model.usesKey && !model.hasKey && model.key.isEmpty && model.pastedMatch == nil }

    private var warning: String? {
        guard case .address(let form) = model.pasted, let url = form.url else { return nil }
        return ConnectionWords.warning(.http(url: url))
    }
}

// MARK: - A connection

private struct ConnectionRow: View {
    let model: ConnectionsModel
    let state: ConnectionState
    let isSelected: Bool
    let logos: Namespace.ID

    var body: some View {
        PlainRow(isSelected: isSelected) {
            model.go(to: .detail(state.id))
        } label: {
            HStack(spacing: NTheme.Space.m) {
                ConnectionLogo(model: model, config: state.config, size: 20)
                    .matchedGeometryEffect(id: model.logoID(state), in: logos)
                    .saturation(sign == .off ? 0 : 1)
                Text(state.config.name).nText(.label, NTheme.textPrimary).lineLimit(1)
            }
            .opacity(sign == .off ? 0.5 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.config.name)
            .accessibilityValue(ConnectionWords.status(state))
            .accessibilityAddTraits(.isButton)
        } controls: { isActive in
            SignView(model: model, state: state, sign: sign, isActive: isActive)
        }
        .nAnimation(.control, value: sign)
    }

    private var sign: RowSign {
        ConnectionWords.sign(state, hasArrived: model.arrived.contains(state.id), isFresh: model.fresh.contains(state.id))
    }
}

/// The right end of a row: one state, or one thing to do.
private struct SignView: View {
    let model: ConnectionsModel
    let state: ConnectionState
    let sign: RowSign
    let isActive: Bool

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
                again(L("Entrar de novo", "Sign in again"))
            case .idle: again(L("Conectar", "Connect"))
            case .offline:
                word(L("sem internet", "offline"))
                Image(systemName: "wifi.slash").font(NTheme.Fonts.symbol(12)).foregroundStyle(NTheme.textSecondary).accessibilityHidden(true)
            case .problem(let words):
                Text(words).nText(.caption, NTheme.warning)
                if isActive { NIconButton("arrow.clockwise", label: L("Tentar de novo", "Try again")) { model.reconnect(state.id) } }
            }
            // What never worked can be put away right here.
            if isFresh, !isWorking, sign != .arrived {
                NIconButton("xmark", label: L("Remover", "Remove")) { model.stop(state.id) }.padding(.trailing, -8)
            }
        }
        .transition(.opacity)
        .id(kind)
    }

    private func word(_ text: String) -> some View { Text(text).nText(.caption, NTheme.textSecondary).lineLimit(1) }

    private func again(_ title: String) -> some View {
        NButton(title, size: .small) { model.reconnect(state.id) }
    }

    private var isFresh: Bool { model.fresh.contains(state.id) }
    private var isWorking: Bool { if case .working = sign { true } else { false } }

    /// One sign fades into the next, but the words of the same one just change.
    private var kind: String { isWorking ? "working" : "\(sign)" }
}

// MARK: - The catalogue

struct CatalogGrid: View {
    let model: ConnectionsModel
    let logos: Namespace.ID
    let cursor: ListItem?

    /// As few rows as the width allows, with about as many services in the last one as in the others.
    static func columns(_ count: Int) -> Int {
        let rows = (count + 7) / 8
        return rows < 2 ? max(count, 7) : (count + rows - 1) / rows
    }

    var body: some View {
        let offered = model.offered, columns = Self.columns(offered.count)
        if !offered.isEmpty {
            if hasRows {
                NSectionHeader(L("Adicionar", "Add")).padding(.top, NTheme.Space.l).padding(.bottom, NTheme.Space.xs)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: NTheme.Space.xs) {
                ForEach(offered) { entry in
                    ServiceCell(model: model, entry: entry, size: columns < 7 ? 30 : 26, isSelected: cursor == .service(entry.id), logos: logos)
                        .id(ListItem.service(entry.id))
                        .transition(.opacity)
                }
            }
            // The cells have room around the logo; the first logo lines up with the names above.
            .padding(.horizontal, -NTheme.Space.m)
            .padding(.top, hasRows ? 0 : NTheme.Space.l)
        }
    }

    private var hasRows: Bool { model.states?.isEmpty == false }
}

private struct ServiceCell: View {
    let model: ConnectionsModel
    let entry: CatalogEntry
    let size: CGFloat
    let isSelected: Bool
    let logos: Namespace.ID
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        Button { model.open(entry) } label: {
            VStack(spacing: NTheme.Space.s) {
                ServiceIcon(id: entry.id, name: entry.name, size: size)
                    .matchedGeometryEffect(id: entry.id, in: logos)
                    .scaleEffect(isHovered && !reduceMotion ? 1.08 : 1)
                Text(ConnectionWords.shortName(entry)).nText(.caption, isHovered || isSelected ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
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
        .nTooltip(entry.summary.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Conectar \(entry.name)", "Connect \(entry.name)"))
        .accessibilityHint(entry.summary.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(entry) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}
