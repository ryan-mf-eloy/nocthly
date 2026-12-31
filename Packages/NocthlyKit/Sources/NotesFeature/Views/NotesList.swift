import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The search and the notes. The arrows move the selection from both; Return goes to the text.
struct NotesList: View {
    @Bindable var model: NotesModel
    let isFocused: FocusState<Bool>.Binding
    @Binding var isSearchFocused: Bool
    /// Only the notes there from the start come in one after another.
    @State private var isEntering = true

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            NSearchField(
                L("Buscar nas notas", "Search notes"), text: $model.query, isFocused: $isSearchFocused,
                onMove: { model.move(by: $0) }, onSubmit: { model.enter() }
            )
            results
        }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            isEntering = false
        }
    }

    @ViewBuilder
    private var results: some View {
        if let message = model.searchFailure {
            NEmptyState(
                L("A busca falhou", "The search failed"), message: message, symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again")
            ) { model.retrySearch() }
        } else if model.isSearching, model.hits?.isEmpty == true {
            nothingFound
        } else {
            list
        }
    }

    private var nothingFound: some View {
        let words = model.query.trimmingCharacters(in: .whitespaces)
        return NEmptyState(
            L("Nada encontrado", "Nothing found"),
            message: L("Nenhuma nota tem “\(words)”.", "No note has “\(words)”."), symbol: "magnifyingglass",
            actionTitle: L("Criar com este título", "Create with this title")
        ) { model.create(body: "# \(words)\n\n") }
    }

    private var list: some View {
        let items = model.visibleItems
        return ScrollViewReader { scroller in
            NScroll(fade: NTheme.Space.xxl) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        row(item, at: index, next: index + 1 < items.count ? items[index + 1].id : nil)
                    }
                }
                .padding(.bottom, NTheme.Space.s)
                .nAnimation(.control, value: items.map(\.id))
            }
            .onChange(of: model.selectedID) { _, id in
                if let id { scroller.scrollTo(id) }
            }
        }
        .focusable()
        .focused(isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            model.move(by: press.key == .upArrow ? -1 : 1, isHeld: press.phase == .repeat)
            return .handled
        }
        .onKeyPress(keys: [.return, .delete, "f"], phases: .down) { press in handle(press) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.isSearching ? L("Resultados da busca", "Search results") : L("Notas", "Notes"))
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .return:
            model.enter()
        case .delete:
            guard let id = model.selectedID else { return .ignored }
            model.delete(id)
        default:
            guard press.modifiers == .command else { return .ignored }
            model.focusSearch()
        }
        return .handled
    }

    private func row(_ item: NoteItem, at index: Int, next: UUID?) -> some View {
        let isSelected = item.id == model.selectedID
        return NoteRow(
            item: item,
            document: model.document?.id == item.id ? model.document : nil,
            terms: model.terms,
            now: model.now(),
            isSelected: isSelected,
            isListFocused: isFocused.wrappedValue,
            showsLine: !isSelected && next != nil && next != model.selectedID,
            onOpen: { model.pick(item.id) },
            onPin: { model.togglePin(item.id) },
            onDelete: { model.delete(item.id) }
        )
        .modifier(RowEntrance(index: index, isAnimated: isEntering))
        .id(item.id)
    }
}

/// `staggeredAppear` for a lazy list: rows that show up later, while scrolling, are simply there.
private struct RowEntrance: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isShown: Bool
    private let index: Int

    init(index: Int, isAnimated: Bool) {
        self.index = index
        _isShown = State(initialValue: !isAnimated)
    }

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 6)
            .onAppear {
                guard !isShown else { return }
                withAnimation(NMotion.route.animation(reduced: reduceMotion).delay(NMotion.staggerDelay(at: index))) { isShown = true }
            }
    }
}
