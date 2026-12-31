import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Shows and folds the list.
struct ListButton: View {
    @Environment(\.nHasKeyboard) private var hasKeyboard
    let model: NotesModel

    var body: some View {
        let title = model.isListVisible ? L("Só a nota", "Only the note") : L("Mostrar a lista", "Show the list")
        NIconButton("sidebar.left", label: keyed(title, "⌘0", if: hasKeyboard)) { model.toggleList() }
            .keyboardShortcut("0")
    }
}

/// The search, and what can be done to the open note while nothing is being looked for.
struct NotesToolbar: View {
    @Bindable var model: NotesModel
    @Binding var isSearchFocused: Bool
    let mirrorFolder: URL?
    @Environment(\.nHasKeyboard) private var hasKeyboard

    var body: some View {
        let isSearching = !model.query.isEmpty || (isSearchFocused && hasKeyboard)
        HStack(spacing: NTheme.Space.xs) {
            if model.hasList {
                NSearchField(
                    L("Buscar nas notas", "Search notes"), text: $model.query, collapses: true, isFocused: $isSearchFocused,
                    onMove: { model.move(by: $0) }, onSubmit: { model.enter() }
                )
            }
            if let document = model.document, !isSearching {
                HStack(spacing: NTheme.Space.xs) {
                    if document.note.event == nil, document.note.meetingID == nil, !document.isBlank {
                        NoteEventChip(model: model, document: document, isCompact: true)
                    }
                    // The header says which project is in use. This note is of another one.
                    if let project = model.desk.project(document.note.projectID), project.id != model.projectID {
                        NProjectChip(model.desk, selected: project.id, isCompact: true, alignment: .trailing) { model.move(document.id, to: $0) }
                    }
                    FaceButton(isOn: document.assist.isOpen, label: keyed(L("Pedir à IA", "Ask AI"), "⌘J", if: hasKeyboard)) {
                        model.toggleAssist()
                    }
                    NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: menu(for: document), width: 236)
                }
                .transition(.opacity)
            }
            NIconButton("plus", label: keyed(L("Nova nota", "New note"), "⌘N", if: hasKeyboard)) { model.create() }
                .keyboardShortcut("n")
                .disabled(model.phase != .ready)
        }
        .nAnimation(.control, value: isSearching)
    }

    private func menu(for document: NoteDocument) -> [NMenuItem] {
        NoteMenu(model: model, document: document, mirrorFolder: mirrorFolder, hasKeyboard: hasKeyboard).items
    }
}

/// What is rarely done to a note, with the little there is to know about it at the top.
private struct NoteMenu {
    let model: NotesModel
    let document: NoteDocument
    let mirrorFolder: URL?
    /// Keys are only worth showing while they work.
    let hasKeyboard: Bool

    var items: [NMenuItem] {
        if document.isBlank { return [folder] + project + (document.isStored ? [.separator, delete] : []) }
        return [.header(about), pin, find] + travel + [.separator, ask, copy, folder] + destinations + project + [.separator, delete]
    }

    /// Where to put it or, while there are no projects, the way to the first one.
    private var project: [NMenuItem] {
        let places = NProject.menu(model.desk, selected: document.note.projectID) { model.move(document.id, to: $0) }
        return [.separator] + (places.isEmpty ? [NProject.newItem(model.notch)] : places)
    }

    private var about: String {
        let count = document.wordCount
        let number = count.formatted(.number.locale(AppLanguage.current.locale))
        let words = count == 1 ? L("1 palavra", "1 word") : L("\(number) palavras", "\(number) words")
        return "\(NoteDates.edited(document.note.updatedAt, now: model.now())) · \(words)"
    }

    private var pin: NMenuItem {
        let isPinned = document.note.isPinned
        let title = isPinned ? L("Desafixar", "Unpin") : L("Fixar no topo", "Pin to the top")
        return NMenuItem(title, symbol: isPinned ? "pin.slash" : "pin") { model.togglePin(document.id) }
    }

    private var find: NMenuItem {
        keyed(L("Buscar nesta nota", "Find in this note"), "magnifyingglass", "⌘F") { model.find() }
    }

    /// Only what there is to undo.
    private var travel: [NMenuItem] {
        let controller = document.controller
        return [
            controller.canUndo ? keyed(L("Desfazer", "Undo"), "arrow.uturn.backward", "⌘Z") { controller.undo() } : nil,
            controller.canRedo ? keyed(L("Refazer", "Redo"), "arrow.uturn.forward", "⇧⌘Z") { controller.redo() } : nil,
        ].compactMap(\.self)
    }

    private func keyed(_ title: String, _ symbol: String, _ keys: String, action: @escaping @MainActor () -> Void) -> NMenuItem {
        NMenuItem(title, symbol: symbol, shortcut: hasKeyboard ? keys : nil, action: action)
    }

    private var ask: NMenuItem {
        NMenuItem(L("Perguntar sobre a nota", "Ask about this note"), symbol: "bubble.left") { model.askAssistant() }
    }

    private var copy: NMenuItem {
        NMenuItem(L("Copiar em Markdown", "Copy as Markdown"), symbol: "doc.on.doc") { model.copyMarkdown() }
    }

    private var folder: NMenuItem {
        let name = mirrorFolder?.lastPathComponent
        let title = name == nil ? L("Espelhar em uma pasta", "Mirror to a folder") : L("Pasta espelhada", "Mirrored folder")
        return NMenuItem(title, symbol: "folder", detail: name) { model.openFolderSettings() }
    }

    private var destinations: [NMenuItem] {
        guard !model.destinations.isEmpty else { return [] }
        return [.separator, .header(L("Enviar para", "Send to"))] + model.destinations.map { destination in
            NMenuItem(destination.name, service: destination.config.catalogID, detail: destination.account) { model.send(to: destination) }
        }
    }

    private var delete: NMenuItem {
        NMenuItem(L("Apagar nota", "Delete note"), symbol: "trash", isDestructive: true) { model.delete(document.id) }
    }
}

/// The face of Nocthly as an icon button.
private struct FaceButton: View {
    let isOn: Bool
    let label: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            NocthlyFace(isActive: false)
                .frame(height: 13)
                .frame(width: 34, height: NTheme.minimumTarget)
                .contentShape(Capsule())
        }
        .buttonStyle(FaceButtonStyle(isOn: isOn))
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct FaceButtonStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View { Surface(configuration: configuration, isOn: isOn) }

    private struct Surface: View {
        let configuration: Configuration
        let isOn: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isOn || isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .background(
                    NTheme.textPrimary.opacity(configuration.isPressed ? 0.2 : isOn ? 0.12 : isHovered ? 0.08 : 0), in: Capsule()
                )
                .onHover { isHovered = $0 }
                .nAnimation(.press, value: isHovered)
        }
    }
}

/// Shortcuts of what may be out of sight, or has another one already.
struct ScreenShortcuts: View {
    let model: NotesModel

    var body: some View {
        ZStack {
            button("f", [.command, .shift]) { model.focusSearch() }
            button("s", [.command, .control]) { model.toggleList() }
            button("j", .command) { model.toggleAssist() }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func button(_ key: KeyEquivalent, _ modifiers: EventModifiers, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) { Color.clear.frame(width: 1, height: 1) }
            .buttonStyle(.plain)
            .focusable(false)
            .keyboardShortcut(key, modifiers: modifiers)
    }
}

/// A name with its keys, which are only worth saying while they work.
func keyed(_ title: String, _ keys: String, if hasKeyboard: Bool) -> String { hasKeyboard ? "\(title) (\(keys))" : title }
