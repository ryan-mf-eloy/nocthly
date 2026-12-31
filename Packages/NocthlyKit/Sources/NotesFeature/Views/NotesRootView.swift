import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The notes screen: the names of the notes and the open one, on the same surface.
///
/// Fills the size `NotchLayout` gives the route and keeps the strip under the notch free of content.
public struct NotesRootView: View {
    @State private var model: NotesModel
    private let settings: SettingsStore

    public init(services: AppServices, notch: NotchModel, settings: SettingsStore) {
        self.init(
            model: NotesModel(
                services: services, notch: notch, instructions: { settings.settings.ai.instructions }, defaults: .standard
            ),
            settings: settings
        )
    }

    init(model: NotesModel, settings: SettingsStore) {
        _model = State(initialValue: model)
        self.settings = settings
    }

    public var body: some View {
        NotesScreen(model: model, settings: settings.settings.notes)
            .task { await model.run() }
            .task { await model.followConnections() }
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
    let settings: AppSettings.Notes
    @FocusState private var isListFocused: Bool
    @State private var isSearchFocused = false

    var body: some View {
        NScreen(model.notch, title: back == nil ? L("Notas", "Notes") : nil, back: back) {
            NotesToolbar(model: model, isSearchFocused: $isSearchFocused, mirrorFolder: settings.mirrorFolder)
        } accessory: {
            if model.hasList {
                ListButton(model: model).transition(.opacity)
            } else {
                // Keeps the title where it is on a screen without buttons before it.
                Color.clear.frame(width: 0, height: 1).padding(.trailing, -NTheme.Space.xs)
            }
        } content: {
            content
        }
        .background { ScreenShortcuts(model: model) }
        .nToast($model.toast)
        .nConfirm(
            isPresented: $model.confirmsPicker,
            title: L("Abrir a janela de arquivos?", "Open the file window?"),
            message: L("Ela é do macOS e aparece se você estiver compartilhando a tela.", "It belongs to macOS and shows if you are sharing your screen."),
            confirmTitle: L("Abrir", "Open")
        ) { model.answerPicker(true) }
        .onChange(of: model.focusRequest) { _, request in move(to: request.target) }
    }

    /// Only after a link was followed. The list is always one click away by itself.
    private var back: NBack? {
        model.previous.map { NBack($0.headline.title ?? L("Nota sem título", "Untitled note")) { model.goBack() } }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            LateSpinner()
        case .failed(let message):
            NEmptyState(
                L("Não foi possível abrir as notas", "Your notes could not be opened"), message: message,
                symbol: "exclamationmark.triangle", actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.load() } }
        case .ready:
            NotesWorkspace(model: model, fontSize: settings.fontSize, isListFocused: $isListFocused)
        }
    }

    private func move(to target: NotesModel.FocusRequest.Target) {
        // The document moves the focus to its editor by itself, once the editor is there.
        isSearchFocused = target == .search
        isListFocused = target == .list
    }
}

/// The names and the note, side by side while the list is there.
private struct NotesWorkspace: View {
    private static let listWidth: CGFloat = 240
    /// Longer lines are hard to follow.
    private static let readingWidth: CGFloat = 620

    let model: NotesModel
    let fontSize: Double
    let isListFocused: FocusState<Bool>.Binding

    var body: some View {
        let isListVisible = model.isListVisible
        HStack(spacing: 0) {
            if isListVisible {
                NotesList(model: model, isFocused: isListFocused)
                    .frame(width: Self.listWidth)
                    .overlay(alignment: .trailing) { NDivider(isVertical: true).padding(.bottom, NTheme.Space.inset) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            note
                .frame(maxWidth: isListVisible ? .infinity : Self.readingWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, isListVisible ? NTheme.Space.xl : NTheme.Space.inset)
                .padding(.trailing, NTheme.Space.inset)
        }
        .nAnimation(.route, value: isListVisible)
    }

    @ViewBuilder
    private var note: some View {
        if let document = model.document {
            NPages(NotePage(document: document), depth: model.trail.count) { page in
                NoteDocumentView(model: model, document: page.document, fontSize: fontSize)
            }
        } else {
            Color.clear
        }
    }
}

/// Each opening of a note is a page of its own, with its own undo.
private nonisolated struct NotePage: Hashable {
    let document: NoteDocument

    static func == (left: NotePage, right: NotePage) -> Bool { left.document === right.document }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(document)) }
}

/// Notes take a few milliseconds to read. Only a reading that takes longer deserves to be seen.
private struct LateSpinner: View {
    @State private var isLate = false

    var body: some View {
        ZStack {
            if isLate { NSpinner(size: 18, color: NTheme.textTertiary).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NMotion.fade, value: isLate)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { isLate = true }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Carregando as notas", "Loading notes"))
    }
}
