import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The row at the height of the notch: where you are at the left, what you can do at the right, nothing under the
/// hardware.
struct NotesHeader: View {
    let model: NotesModel

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.notch.notchSize.width + NTheme.Space.l, height: 1)
            trailing.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(model.notch.notchSize.height, NTheme.minimumTarget + 4))
    }

    private var leading: some View {
        HStack(spacing: NTheme.Space.xs) {
            if model.isListVisible {
                if model.document != nil {
                    NIconButton("sidebar.left", label: L("Só a nota (⌃⌘S)", "Only the note (⌃⌘S)")) { model.toggleList() }
                        .keyboardShortcut("s", modifiers: [.command, .control])
                }
                Text(L("Notas", "Notes"))
                    .font(NTheme.Fonts.title)
                    .foregroundStyle(NTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, model.document == nil ? NTheme.Space.xs : 0)
            } else {
                NButton(L("Notas", "Notes"), symbol: "chevron.left", size: .small) { model.toggleList() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .nTooltip(L("Mostrar a lista (⌃⌘S)", "Show the list (⌃⌘S)"))
            }
        }
    }

    private var trailing: some View {
        HStack(spacing: NTheme.Space.xs) {
            if let document = model.document {
                NoteActions(model: model, document: document)
            }
            NIconButton("square.and.pencil", label: L("Nova nota (⌘N)", "New note (⌘N)"), kind: .surface) { model.create() }
                .keyboardShortcut("n")
                .disabled(model.phase != .ready)
        }
    }
}

/// Pin and the rest of what can be done to the open note.
private struct NoteActions: View {
    let model: NotesModel
    let document: NoteDocument

    var body: some View {
        let isPinned = document.note.isPinned
        NIconButton(
            isPinned ? "pin.fill" : "pin", label: isPinned ? L("Desafixar", "Unpin") : L("Fixar no topo", "Pin to the top"),
            isSelected: isPinned
        ) { model.togglePin(document.id) }
        NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: items, width: 236)
    }

    private var items: [NMenuItem] {
        let isBlank = document.isBlank
        let controller = document.controller
        return [
            NMenuItem(L("Perguntar sobre a nota", "Ask about this note"), symbol: "bubble.left", isEnabled: !isBlank) { model.askAssistant() },
            NMenuItem(L("Copiar em Markdown", "Copy as Markdown"), symbol: "doc.on.doc", isEnabled: !isBlank) { model.copyMarkdown() },
            .separator,
            NMenuItem(L("Desfazer", "Undo"), symbol: "arrow.uturn.backward", shortcut: "⌘Z", isEnabled: controller.canUndo) { controller.undo() },
            NMenuItem(L("Refazer", "Redo"), symbol: "arrow.uturn.forward", shortcut: "⇧⌘Z", isEnabled: controller.canRedo) { controller.redo() },
            .separator,
            NMenuItem(L("Apagar nota", "Delete note"), symbol: "trash", isDestructive: true) { model.delete(document.id) },
        ]
    }
}
