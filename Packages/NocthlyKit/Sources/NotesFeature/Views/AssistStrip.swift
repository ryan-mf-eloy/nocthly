import Accessibility
import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// The AI, next to the text it is about: what to ask, what it is writing, and whether that stays. Never over the whole
/// note, and never in the way of going on writing.
struct AssistLayer: View {
    let model: NotesModel
    let document: NoteDocument
    /// Where it was, while it goes away.
    @State private var lastFrame: CGRect?

    var body: some View {
        let isOpen = document.assist.isOpen
        let frame = document.controller.markFrame
        NextToText(isOpen ? frame : lastFrame, prefersBelow: true) {
            if isOpen { AssistStrip(model: model, document: document, assist: document.assist).transition(.floating) }
        }
        .nAnimation(.control, value: isOpen)
        .onChange(of: frame, initial: true) { _, new in
            if document.assist.isOpen { lastFrame = new }
        }
    }
}

private struct AssistStrip: View {
    let model: NotesModel
    let document: NoteDocument
    let assist: NoteAssist

    var body: some View {
        Group {
            switch assist.stage {
            case .closed: EmptyView()
            case .asking: AssistQuestion(model: model, assist: assist)
            case .writing: AssistWriting(assist: assist)
            case .ready(let result): AssistWaiting(document: document, assist: assist, result: result)
            case .applied(let result, let placement):
                AssistAnswer(document: document, assist: assist, isShort: result.isSuspiciouslyShort, replaced: placement == .replace)
            case .unchanged: AssistUnchanged(assist: assist)
            case .failed(let message, let needsSettings): failure(message, needsSettings: needsSettings)
            case .unavailable: unavailable
            }
        }
        .transition(.opacity)
        .editorStrip()
        .nAnimation(.control, value: assist.stage)
        .onChange(of: announcement) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Inteligência artificial", "Artificial intelligence"))
        .accessibilityAction(.escape) { model.closeAssist() }
    }

    private var announcement: String? {
        switch assist.stage {
        case .writing: L("Escrevendo", "Writing")
        case .applied: L("O texto mudou. Mantenha ou desfaça.", "The text changed. Keep it or undo it.")
        case .ready: L("O texto está pronto", "The text is ready")
        case .failed(let message, _): message
        case .closed, .asking, .unchanged, .unavailable: nil
        }
    }

    private func failure(_ message: String, needsSettings: Bool) -> some View {
        HStack(spacing: NTheme.Space.s) {
            sentence(message)
            if needsSettings {
                NButton(L("Abrir ajustes", "Open settings")) { model.openAISettings() }
            } else {
                NButton(L("Tentar de novo", "Try again")) { assist.retry() }
            }
            close
        }
    }

    private var unavailable: some View {
        HStack(spacing: NTheme.Space.s) {
            sentence(L("Nenhuma IA conectada", "No AI connected"))
            NButton(L("Conectar", "Connect"), kind: .primary) { model.openAISettings() }
            close
        }
    }

    private func sentence(_ text: String) -> some View {
        Text(text)
            .nText(.body, NTheme.textPrimary)
            .lineLimit(3)
            .frame(maxWidth: 220, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, NTheme.Space.s)
            .padding(.vertical, NTheme.Space.xs)
    }

    private var close: some View {
        NIconButton("xmark", label: L("Fechar", "Close")) { model.closeAssist() }.keyboardShortcut(.cancelAction)
    }
}

/// A request in the person's words, or one of the usual ones. The arrows go through them and Return runs the one lit.
private struct AssistQuestion: View {
    let model: NotesModel
    @Bindable var assist: NoteAssist

    var body: some View {
        VStack(spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.xs) {
                NTextField(placeholder, text: $assist.request, autofocus: true) { model.submitRequest() }
                    .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                        assist.moveHighlight(by: press.key == .upArrow ? -1 : 1)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        model.closeAssist()
                        return .handled
                    }
                button
            }
            .padding(.leading, NTheme.Space.s)
            if assist.canUseText { choices }
        }
        .frame(width: 284)
    }

    @ViewBuilder
    private var button: some View {
        if assist.request.contains(where: { !$0.isWhitespace }) {
            NIconButton("arrow.up", label: L("Pedir", "Ask"), kind: .primary) { model.submitRequest() }
        } else {
            NIconButton("xmark", label: L("Fechar", "Close")) { model.closeAssist() }
        }
    }

    private var choices: some View {
        let actions = NoteAIAction.all
        return Grid(horizontalSpacing: 2, verticalSpacing: 0) {
            ForEach(Array(stride(from: 0, to: actions.count, by: 2)), id: \.self) { index in
                GridRow {
                    choice(index)
                    if index + 1 < actions.count { choice(index + 1) }
                }
            }
        }
    }

    private func choice(_ index: Int) -> some View {
        AssistChoice(action: NoteAIAction.all[index], isHighlighted: assist.highlighted == index) {
            model.runAssist(NoteAIAction.all[index])
        }
    }

    private var placeholder: String {
        if assist.selection != nil { return L("Peça uma mudança no trecho", "Ask to change this part") }
        return assist.canUseText ? L("Peça uma mudança na nota", "Ask to change the note") : L("Peça um texto", "Ask for a text")
    }
}

/// One of the usual requests, like a line of a menu.
private struct AssistChoice: View {
    let action: NoteAIAction
    let isHighlighted: Bool
    let onRun: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        let isLit = isHighlighted || isHovered
        Button(action: onRun) {
            HStack(spacing: NTheme.Space.s) {
                Image(systemName: action.symbol).font(NTheme.Fonts.symbol(12)).frame(width: 16)
                    .foregroundStyle(isLit ? NTheme.textPrimary : NTheme.textSecondary)
                Text(action.title).nText(.body, NTheme.textPrimary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NTheme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(
                isLit ? NTheme.surfaceActive : .clear, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// The last words written, so the person sees that it goes on. The light over the text says for which part.
private struct AssistWriting: View {
    let assist: NoteAssist

    var body: some View {
        let words = PlainLine.last(of: assist.output)
        HStack(spacing: NTheme.Space.s) {
            NocthlyFace(mood: .thinking).frame(height: 13).foregroundStyle(NTheme.textPrimary).accessibilityHidden(true)
            Text(words ?? L("Pensando", "Thinking"))
                .nText(.body, NTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.head)
                .frame(width: words == nil ? nil : 220, alignment: .leading)
            NIconButton("stop.fill", label: L("Parar", "Stop")) { assist.interrupt() }
        }
        .padding(.leading, NTheme.Space.s)
        .nAnimation(.control, value: words == nil)
    }
}

/// The text already changed. It stays with one click, and goes back with another.
private struct AssistAnswer: View {
    let document: NoteDocument
    let assist: NoteAssist
    let isShort: Bool
    let replaced: Bool

    var body: some View {
        let hasKeys = document.controller.isFocused
        HStack(spacing: NTheme.Space.xs) {
            if isShort {
                Text(L("Ficou bem menor", "Much shorter")).nText(.caption, NTheme.warning).padding(.horizontal, NTheme.Space.s)
            }
            NButton(L("Manter", "Keep") + (hasKeys ? "  ⇥" : ""), kind: .primary) { assist.keep() }
                .accessibilityLabel(L("Manter", "Keep"))
            NButton(L("Desfazer", "Undo") + (hasKeys ? "  esc" : ""), kind: .ghost) { assist.undo() }
                .accessibilityLabel(L("Desfazer", "Undo"))
            NIconButton("arrow.clockwise", label: L("Escrever de novo", "Write it again")) { assist.retry() }
            if replaced {
                NIconButton("plus.square.on.square", label: L("Manter os dois", "Keep both")) { assist.keepBoth() }
            }
        }
    }
}

/// The person wrote in the note meanwhile, so the text does not go in by itself.
private struct AssistWaiting: View {
    let document: NoteDocument
    let assist: NoteAssist
    let result: NoteAIResult

    var body: some View {
        let replaces = result.suggestedPlacement(in: document.text, selected: document.controller.selectedText) == .replace
        HStack(spacing: NTheme.Space.xs) {
            Text(PlainLine.first(of: result.output) ?? "")
                .nText(.body, NTheme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: 200, alignment: .leading)
                .padding(.horizontal, NTheme.Space.s)
            NButton(replaces ? L("Substituir", "Replace") : L("Inserir", "Insert"), kind: .primary) { assist.accept() }
            NIconButton("xmark", label: L("Descartar", "Discard")) { assist.close() }
        }
    }
}

private struct AssistUnchanged: View {
    let assist: NoteAssist

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            NCheckmark(size: 13)
            Text(L("Nada para mudar", "Nothing to change")).nText(.body, NTheme.textPrimary)
        }
        .padding(.horizontal, NTheme.Space.s)
        .frame(height: NTheme.minimumTarget)
        .task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { assist.close() }
        }
    }
}
