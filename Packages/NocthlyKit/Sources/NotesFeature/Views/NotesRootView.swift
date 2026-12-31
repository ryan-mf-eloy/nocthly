import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The notes screen: a list and the open note, or the note alone.
///
/// Fills the size `NotchLayout` gives the route and keeps the strip under the notch free of content.
public struct NotesRootView: View {
    @State private var model: NotesModel
    private let settings: SettingsStore

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(
            model: NotesModel(services: services, notch: notch, instructions: { settings.settings.ai.instructions }),
            settings: settings
        )
    }

    init(model: NotesModel, settings: SettingsStore) {
        _model = State(initialValue: model)
        self.settings = settings
    }

    public var body: some View {
        NotesScreen(model: model, fontSize: settings.settings.notes.fontSize)
            .task { await model.run() }
            .onChange(of: model.notch.state.route) { _, route in model.follow(route) }
            .onChange(of: model.notch.state.isExpanded) { _, isExpanded in
                // The view stays for a moment while the panel closes. The text does not wait for it.
                if !isExpanded { model.saveNow() }
            }
            .onDisappear { model.leave() }
    }
}

private struct NotesScreen: View {
    @Bindable var model: NotesModel
    let fontSize: Double
    @FocusState private var isListFocused: Bool
    @State private var isSearchFocused = false

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            NotesHeader(model: model)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, NTheme.Space.l)
        .padding(.bottom, NTheme.Space.m)
        .background { searchShortcut }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.confirmsPicker,
            title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Ela é do macOS e aparece se você estiver compartilhando a tela.", "It belongs to macOS and shows if you are sharing your screen."),
            confirmTitle: L("Abrir", "Open")
        ) { model.answerPicker(true) }
        .onChange(of: model.focusRequest) { _, request in move(to: request.target) }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            NotesSkeleton(showsList: model.isListVisible)
        case .failed(let message):
            NEmptyState(
                L("Não foi possível abrir as notas", "Your notes could not be opened"), message: message,
                symbol: "exclamationmark.triangle", actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.load() } }
        case .ready where model.items.isEmpty && model.document == nil:
            NEmptyState(
                L("Nenhuma nota ainda", "No notes yet"),
                message: L("Guarde uma ideia, uma lista ou o que não pode esquecer.", "Keep an idea, a list or anything you should not forget."),
                actionTitle: L("Escrever a primeira", "Write the first one")
            ) { model.create() }
        case .ready:
            NotesWorkspace(model: model, fontSize: fontSize, isListFocused: $isListFocused, isSearchFocused: $isSearchFocused)
        }
    }

    /// The search field may be out of sight, so its shortcut lives here.
    private var searchShortcut: some View {
        Button { model.focusSearch() } label: { Color.clear.frame(width: 1, height: 1) }
            .buttonStyle(.plain)
            .focusable(false)
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .opacity(0)
            .accessibilityHidden(true)
    }

    private func move(to target: NotesModel.FocusRequest.Target) {
        // The document moves the focus to its editor by itself, once the editor is there.
        isSearchFocused = target == .search
        isListFocused = target == .list
    }
}

/// The list and the note, side by side while there is a list.
private struct NotesWorkspace: View {
    /// Narrow enough to leave the note a comfortable line.
    private static let listWidth: CGFloat = 224
    /// Longer lines are hard to follow.
    private static let readingWidth: CGFloat = 600

    let model: NotesModel
    let fontSize: Double
    let isListFocused: FocusState<Bool>.Binding
    @Binding var isSearchFocused: Bool

    var body: some View {
        let isListVisible = model.isListVisible
        HStack(spacing: 0) {
            if isListVisible {
                NotesList(model: model, isFocused: isListFocused, isSearchFocused: $isSearchFocused)
                    .frame(width: Self.listWidth)
                    .padding(.trailing, NTheme.Space.m)
                    .overlay(alignment: .trailing) { FadingLine() }
                    .padding(.trailing, NTheme.Space.m)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            document
                .frame(maxWidth: isListVisible ? .infinity : Self.readingWidth)
                .frame(maxWidth: .infinity)
        }
        .nAnimation(.route, value: isListVisible)
    }

    @ViewBuilder
    private var document: some View {
        if let document = model.document {
            NoteDocumentView(model: model, document: document, fontSize: fontSize).id(ObjectIdentifier(document))
        } else {
            NEmptyState(L("Nenhuma nota aberta", "No open note"), message: L("Escolha uma na lista.", "Choose one from the list."))
        }
    }
}

/// A vertical hairline that melts at both ends.
private struct FadingLine: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, NTheme.line, NTheme.line, NTheme.line, .clear], startPoint: .top, endPoint: .bottom
        )
        .frame(width: 1)
        .accessibilityHidden(true)
    }
}

/// The shape of what is about to appear. It does not move: loading takes a few milliseconds.
private struct NotesSkeleton: View {
    let showsList: Bool

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xxl) {
            if showsList {
                VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                    Capsule().fill(NTheme.surface).frame(height: 34)
                    ForEach([120, 96, 140, 84, 110, 128], id: \.self) { width in
                        VStack(alignment: .leading, spacing: 7) {
                            bar(width: width, height: 9)
                            bar(width: width * 1.35, height: 7).opacity(0.6)
                        }
                        .padding(.leading, 10)
                    }
                }
                .frame(width: 224, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: NTheme.Space.l) {
                Capsule().fill(NTheme.surface).frame(height: 36)
                bar(width: 210, height: 16)
                ForEach([340, 300, 320, 180], id: \.self) { bar(width: $0, height: 8).opacity(0.7) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement()
        .accessibilityLabel(L("Carregando as notas", "Loading notes"))
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(NTheme.surface).frame(width: width, height: height)
    }
}
