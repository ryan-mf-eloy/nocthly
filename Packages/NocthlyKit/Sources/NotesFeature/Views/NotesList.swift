import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The names of the notes, or what a search found. The arrows move the selection and Return goes to the text.
struct NotesList: View {
    let model: NotesModel
    let isFocused: FocusState<Bool>.Binding
    /// Only the notes there from the start come in one after another.
    @State private var isEntering: Bool

    init(model: NotesModel, isFocused: FocusState<Bool>.Binding) {
        self.model = model
        self.isFocused = isFocused
        _isEntering = State(initialValue: !model.hasListEntered)
    }

    var body: some View {
        Group {
            if let message = model.searchFailure { failure(message) } else { list }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            isEntering = false
            model.hasListEntered = true
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Text(L("A busca falhou", "The search failed")).nText(.body, NTheme.textPrimary)
            Text(message).nText(.caption, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            NButton(L("Tentar de novo", "Try again")) { model.retrySearch() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, NTheme.Space.inset)
        .padding(.trailing, NTheme.Space.l)
        .padding(.top, NTheme.Space.m)
    }

    private var list: some View {
        let items = model.visibleItems
        return ScrollViewReader { scroller in
            NScroll {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in row(item, at: index) }
                    if let title = model.titleToCreate {
                        NewNoteRow(title: title) { model.create(title: title) }.transition(.opacity)
                    }
                }
                .padding(.leading, NTheme.Space.inset)
                .padding(.trailing, NTheme.Space.l)
                // The names and the first line of the note start at the same height.
                .padding(.top, 6)
                .padding(.bottom, NTheme.Space.l)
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

    private func row(_ item: NoteItem, at index: Int) -> some View {
        NoteRow(
            item: item,
            project: model.project(of: item),
            desk: model.desk,
            document: model.document?.id == item.id ? model.document : nil,
            terms: model.terms,
            now: model.now(),
            isSelected: item.id == model.selectedID,
            isListFocused: isFocused.wrappedValue,
            onOpen: { model.pick(item.id) },
            onPin: { model.togglePin(item.id) },
            onDelete: { model.delete(item.id) }
        )
        .modifier(RowEntrance(index: index, isAnimated: isEntering))
        .id(item.id)
    }
}

/// Turns what was looked for, and is not there, into a note.
private struct NewNoteRow: View {
    let title: String
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NTheme.Space.s) {
                Image(systemName: "plus").font(NTheme.Fonts.symbol(12)).accessibilityHidden(true)
                Text(L("Criar “\(title)”", "Create “\(title)”")).nText(.body).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .frame(minHeight: NTheme.Space.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoteRowStyle(isSelected: false, isListFocused: false))
        .focusable(false)
        .onHover { isHovered = $0 }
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
