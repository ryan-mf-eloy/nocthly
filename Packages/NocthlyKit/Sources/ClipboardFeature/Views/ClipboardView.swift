import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The screen: the grid, or what is there instead of it, and one clip seen large.
struct ClipboardView: View {
    @Bindable var model: ClipboardModel
    @State private var isSearchFocused = false
    /// Of the clip seen large.
    @State private var lookHeight: CGFloat?
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        NScreen(model.notch, title: title, back: back) {
            if let open = model.open {
                LookActions(clip: open.clip, model: model) { copy(open.clip, asPlainText: true) }.transition(.opacity)
            } else {
                ClipHeader(model: model, isSearchFocused: $isSearchFocused, onKey: { handle($0) }, onReturn: { finish(asPlainText: false) })
                    .transition(.opacity)
            }
        } content: {
            ZStack {
                // It stays below, so that coming back finds everything as it was.
                main
                    .opacity(model.open == nil ? 1 : 0)
                    .offset(x: model.open == nil || reduceMotion ? 0 : -36)
                    .allowsHitTesting(model.open == nil)
                    .accessibilityHidden(model.open != nil)
                if let open = model.open {
                    ClipLargeView(tile: open, model: model, onKey: { handle($0) }, onHeight: { lookHeight = $0 }) { copy(open.clip, asPlainText: $0) }
                        .id(open.id)
                        .transition(.opacity.combined(with: .offset(x: reduceMotion ? 0 : 36)))
                }
            }
            .nAnimation(.page, value: model.openID)
        }
        .nToast($model.toast)
        .onAppear { model.notch.fitPanel(height: height) }
        .onChange(of: height) { model.notch.fitPanel(height: height) }
        // Typing goes on where it was.
        .onChange(of: model.openID) { _, id in if id == nil { isSearchFocused = true } }
    }

    // MARK: Where one is

    private var title: String? {
        if model.open != nil { return nil }
        return model.kind.map(ClipWords.plural) ?? L("Copiados", "Clipboard")
    }

    /// One kind only is a place one comes back from, like a clip seen large.
    private var back: NBack? {
        let model = model
        if model.open != nil { return NBack(model.kind.map(ClipWords.plural) ?? L("Copiados", "Clipboard")) { model.closeLook() } }
        return model.kind == nil ? nil : NBack(L("Copiados", "Clipboard")) { model.kind = nil }
    }

    // MARK: What is there

    private enum Content: Hashable {
        case loading, failed, firstUse, blocked, paused, empty, nothingFound, grid
    }

    private var state: Content {
        switch model.phase {
        case .loading: return .loading
        case .failed: return .failed
        case .loaded: break
        }
        if !model.plan.isEmpty { return .grid }
        if model.isSearching { return .nothingFound }
        return switch model.status?.state {
        case .off: .firstUse
        case .blocked: .blocked
        case .paused: .paused
        case .watching: .empty
        case nil: .loading
        }
    }

    private var main: some View {
        VStack(spacing: 0) {
            line
            Group {
                switch state {
                case .loading: LateSpinner(label: L("Carregando", "Loading"))
                case .failed:
                    NEmptyState(
                        L("Não deu para abrir os copiados", "The clipboard could not be opened"), symbol: "exclamationmark.triangle",
                        actionTitle: L("Tentar de novo", "Try again")
                    ) { Task { await model.retry() } }
                case .firstUse: ClipFirstUse(isStarting: model.isStarting, visitsSites: model.visitsSites) { model.turnOn() }
                case .blocked:
                    NEmptyState(
                        L("O macOS está bloqueando", "macOS is blocking this"),
                        message: L("Permita sempre o Nocthly nos Ajustes do Sistema para ele ver o que você copia.", "Always allow Nocthly in System Settings so it can see what you copy."),
                        symbol: "hand.raised", actionTitle: L("Abrir Ajustes do Sistema", "Open System Settings")
                    ) { model.services.clipboard.openSettings() }
                case .paused:
                    NEmptyState(pausedText, symbol: "pause.circle", actionTitle: L("Voltar a guardar", "Resume")) { model.resume() }
                case .empty:
                    NEmptyState(
                        L("Copie algo em qualquer app", "Copy something in any app"), message: L("Aparece aqui na hora.", "It shows up here right away."),
                        symbol: "square.on.square"
                    )
                case .nothingFound:
                    NEmptyState(
                        L("Nada com “\(model.query)”", "Nothing with “\(model.query)”"), symbol: "magnifyingglass", actionTitle: L("Limpar busca", "Clear search")
                    ) { model.query = "" }
                case .grid:
                    ClipGrid(model: model, hasSelection: hasKeyboard && model.open == nil) { clip, isPlain in copy(clip, asPlainText: isPlain) }
                }
            }
            .transition(.opacity)
        }
        .nAnimation(.page, value: state)
        .nAnimation(.control, value: model.refusal)
        .nAnimation(.control, value: model.status?.state)
    }

    // MARK: The line above

    private enum Line: Hashable { case refusal(ClipRefusal), paused, blocked, off }

    private var lineKind: Line? {
        if let refusal = model.refusal { return .refusal(refusal) }
        // Where there is nothing else to see, the whole screen says it.
        guard state == .grid || state == .nothingFound else { return nil }
        return switch model.status?.state {
        case .paused: .paused
        case .blocked: .blocked
        case .off: .off
        case .watching, nil: nil
        }
    }

    @ViewBuilder private var line: some View {
        Group {
            switch lineKind {
            case .refusal(let refusal):
                RefusalLine(refusal: refusal) { openSettings() } onDone: { model.dismissRefusal() }
            case .paused: ClipLine(symbol: "pause.circle", text: pausedText, actionTitle: L("Voltar a guardar", "Resume")) { model.resume() }
            case .blocked:
                ClipLine(
                    symbol: "hand.raised", text: L("O macOS está bloqueando", "macOS is blocking this"),
                    detail: L("Permita sempre o Nocthly", "Always allow Nocthly"), actionTitle: L("Abrir Ajustes do Sistema", "Open System Settings")
                ) { model.services.clipboard.openSettings() }
            case .off:
                ClipLine(symbol: "circle.dashed", text: L("Nada novo é guardado", "Nothing new is saved"), actionTitle: L("Ligar", "Turn on")) { model.turnOn() }
            case nil: EmptyView()
            }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .transition(.opacity.combined(with: .offset(y: -6)))
    }

    private var pausedText: String {
        if case .paused(let date) = model.status?.state { ClipWords.paused(until: date) } else { ClipWords.paused(until: nil) }
    }

    private func openSettings() {
        model.dismissRefusal()
        model.notch.send(.open(.settings(.clipboard)))
    }

    /// As tall as what there is to see, with room for a menu.
    private var height: CGFloat? {
        guard model.open == nil else { return lookHeight.flatMap { fitting($0 + ClipLargeView.footer) } }
        let line = lineKind == nil ? 0 : ClipLine.height
        switch state {
        case .loading: return nil
        case .firstUse: return 268
        case .blocked: return 268
        case .paused, .empty, .nothingFound, .failed: return 250 + line
        case .grid: return fitting(line + model.plan.height + NTheme.Space.xl)
        }
    }

    private func fitting(_ content: CGFloat) -> CGFloat? {
        let height = max(model.notch.notchSize.height, 30) + NTheme.Space.xs + content
        return height >= NotchLayout.size(for: .clipboard).height ? nil : max(height, 280)
    }

    // MARK: Acting

    private func copy(_ clip: Clip, asPlainText: Bool) {
        Task {
            guard await model.copy(clip, asPlainText: asPlainText) else { return }
            // The next thing is to paste it, and for that the app in front needs its keyboard.
            if hasKeyboard { model.notch.returnKeyboard() }
            AccessibilityNotification.Announcement(L("Copiado", "Copied")).post()
        }
    }

    /// Return: it is in the clipboard and the panel is out of the way.
    private func finish(asPlainText: Bool) {
        guard let clip = model.selected else { return }
        Task { if await model.copy(clip, asPlainText: asPlainText) { model.notch.send(.close) } }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        let isOpen = model.open != nil
        if press.modifiers.contains(.command) {
            switch press.key {
            case .delete, "\u{7F}": return act(press) { await model.delete($0) }
            case "p": return act(press) { await model.togglePin($0) }
            case "y": return act(press) { isOpen ? model.closeLook() : model.look(at: $0) }
            default: return .ignored
            }
        }
        switch press.key {
        case .leftArrow: model.move(.left)
        case .rightArrow: model.move(.right)
        // Seen large there is only one, and the next one is the next one.
        case .upArrow: if isOpen { return .ignored } else { model.move(.up) }
        case .downArrow: if isOpen { return .ignored } else { model.move(.down) }
        case .return:
            guard press.phase == .down else { return .handled }
            finish(asPlainText: press.modifiers.contains(.option))
        case .space where isOpen: if press.phase == .down { model.closeLook() }
        // Between words it is a space.
        case .space where model.query.isEmpty: if press.phase == .down, let clip = model.selected { model.look(at: clip) }
        case .escape where isOpen: model.closeLook()
        // With nothing to clear, one Esc is enough to go.
        case .escape where model.query.isEmpty: model.notch.send(.escape)
        default: return .ignored
        }
        return .handled
    }

    private func act(_ press: KeyPress, _ action: @escaping @MainActor (Clip) async -> Void) -> KeyPress.Result {
        guard press.phase == .down, let clip = model.selected else { return .handled }
        Task { await action(clip) }
        return .handled
    }
}

/// What can be done to a clip seen large. Copying it again is the button below.
private struct LookActions: View {
    let clip: Clip
    let model: ClipboardModel
    let onPlain: @MainActor () -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            NIconButton(clip.isPinned ? "pin.fill" : "pin", label: clip.isPinned ? L("Soltar", "Unpin") : L("Fixar", "Pin"), isSelected: clip.isPinned) {
                Task { await model.togglePin(clip) }
            }
            if clip.hasFormatting { NIconButton("textformat", label: L("Copiar só o texto", "Copy the text only"), action: onPlain) }
            NIconButton("bubble.left", label: L("Perguntar sobre isto", "Ask about this")) { Task { await model.ask(about: clip) } }
            NIconButton("trash", label: L("Apagar", "Delete")) { Task { await model.delete(clip) } }
        }
    }
}
