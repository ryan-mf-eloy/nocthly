import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Search, filter and the rest. The search takes the room of the others while it is open.
struct ClipHeader: View {
    @Bindable var model: ClipboardModel
    @Binding var isSearchFocused: Bool
    let onKey: @MainActor (KeyPress) -> KeyPress.Result
    let onReturn: @MainActor () -> Void
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nReturnKeyboard) private var returnKeyboard

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            if canSearch {
                if !isSearching, model.kinds.count > 1 {
                    NMenu(icon: "line.3.horizontal.decrease", label: L("Filtrar", "Filter"), items: filters, width: 170).transition(.opacity)
                }
                NSearchField(
                    L("Buscar nos copiados", "Search the clipboard"), text: $model.query, collapses: true, autofocus: true, isFocused: $isSearchFocused,
                    onKey: onKey, onSubmit: onReturn
                )
            }
            if isSearching, model.query.isEmpty {
                NIconButton("xmark", label: L("Fechar a busca", "Close the search")) { returnKeyboard() }.transition(.opacity)
            } else if !isSearching, model.status != nil {
                NMenu(icon: "ellipsis", label: L("Mais opções", "More options"), items: options, width: 230).transition(.opacity)
            }
        }
        .nAnimation(.control, value: isSearching)
        .nAnimation(.control, value: canSearch)
    }

    private var isSearching: Bool { (isSearchFocused && hasKeyboard && canSearch) || !model.query.isEmpty }
    private var canSearch: Bool { !model.plan.isEmpty || model.isSearching || model.kind != nil }

    private var filters: [NMenuItem] {
        [NMenuItem(L("Tudo", "Everything"), symbol: "square.grid.2x2", isSelected: model.kind == nil) { model.kind = nil }]
            + model.kinds.map { kind in
                NMenuItem(ClipWords.plural(kind), symbol: ClipWords.symbol(kind), isSelected: model.kind == kind) { model.kind = kind }
            }
    }

    private var options: [NMenuItem] {
        let settings = NMenuItem(L("Ajustes", "Settings"), symbol: "slider.horizontal.3") { model.notch.send(.open(.settings(.clipboard))) }
        switch model.status?.state {
        case .watching: return [
            NMenuItem(L("Pausar por uma hora", "Pause for an hour"), symbol: "pause.circle") { model.pause(for: 3_600) },
            NMenuItem(L("Pausar até eu voltar", "Pause until I am back"), symbol: "pause") { model.pause(for: nil) },
            .separator, settings,
        ]
        case .paused: return [NMenuItem(L("Voltar a guardar", "Start keeping again"), symbol: "play") { model.resume() }, .separator, settings]
        case .off, .blocked, nil: return [settings]
        }
    }
}
