import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// The open note: formatting, text, the AI box when it is open, and a quiet line with the count and the save state.
struct NoteDocumentView: View {
    let model: NotesModel
    let document: NoteDocument
    let fontSize: Double
    @State private var meetingTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            FormatBar(controller: document.controller, assist: document.assist)
            if case .failed(let message) = document.status {
                NBanner(
                    L("Esta nota ainda não foi salva", "This note is not saved yet"), message: message, kind: .danger,
                    actionTitle: L("Tentar de novo", "Try again")
                ) { document.retrySaving() }
            }
            if let meetingID = document.note.meetingID, let meetingTitle {
                MeetingLink(title: meetingTitle) { model.openMeeting(meetingID) }.transition(.opacity)
            }
            NoteTextView(model: model, document: document, fontSize: fontSize)
            AssistSlot(model: model, document: document)
            StatusLine(document: document, now: model.now)
        }
        .animation(NMotion.fade, value: meetingTitle)
        .task(id: document.note.meetingID) { meetingTitle = await model.meetingTitle(for: document.note.meetingID) }
        .task(id: model.focusRequest) { await focusEditorIfAsked() }
    }

    private func focusEditorIfAsked() async {
        guard model.focusRequest.target == .editor, !document.assist.isOpen else { return }
        document.controller.focus()
        // While the panel is still opening, its window does not have the keyboard yet and ignores the first try.
        try? await Task.sleep(for: .milliseconds(80))
        if !Task.isCancelled { document.controller.focus() }
    }
}

/// Apart from the rest, because it is drawn again with every key.
private struct NoteTextView: View {
    let model: NotesModel
    @Bindable var document: NoteDocument
    let fontSize: Double

    var body: some View {
        MarkdownEditor(
            text: $document.editorText,
            controller: document.controller,
            fontSize: fontSize,
            placeholder: L("Escreva, ou digite / para ver as opções", "Write, or type / to see the options"),
            hooks: model.editorHooks
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(L("Texto da nota", "Note text"))
    }
}

/// Where the note came from, and the way back there.
private struct MeetingLink: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        NButton(title, symbol: "waveform", size: .small, action: action)
            .nTooltip(L("Abrir a reunião", "Open the meeting"))
            .accessibilityHint(L("Abre a reunião de onde veio a nota", "Opens the meeting this note came from"))
    }
}

private struct StatusLine: View {
    let document: NoteDocument
    let now: () -> Date

    var body: some View {
        let words = document.wordCount
        HStack(spacing: NTheme.Space.s) {
            Text(words == 1 ? L("1 palavra", "1 word") : L("\(words.formatted(number)) palavras", "\(words.formatted(number)) words"))
                .font(NTheme.Fonts.number(11, weight: .regular))
                .opacity(document.isBlank ? 0 : 1)
            Spacer(minLength: 0)
            Text(status).contentTransition(.opacity)
        }
        .font(NTheme.Fonts.caption)
        .foregroundStyle(NTheme.textSecondary)
        .lineLimit(1)
        .frame(height: 16)
        .animation(NMotion.fade, value: status)
        .accessibilityElement(children: .combine)
    }

    private var number: IntegerFormatStyle<Int> { .number.locale(AppLanguage.current.locale) }

    private var status: String {
        switch document.status {
        case .untouched(let editedAt): NoteDates.edited(editedAt, now: now())
        case .new: ""
        case .saving: L("Salvando…", "Saving…")
        case .saved: L("Salva", "Saved")
        case .failed: L("Não foi salva", "Not saved")
        }
    }
}

/// The AI box comes up from the bottom and makes room for itself, so the original stays readable above the preview.
private struct AssistSlot: View {
    let model: NotesModel
    let document: NoteDocument

    var body: some View {
        ZStack {
            if document.assist.isOpen {
                AssistCard(
                    assist: document.assist,
                    onAskAssistant: { model.askAssistant() },
                    onOpenSettings: { model.openAISettings() },
                    onClose: {
                        document.assist.close()
                        document.controller.focus()
                    }
                )
                .transition(.offset(y: 16).combined(with: .opacity))
            }
        }
        .nAnimation(.control, value: document.assist.isOpen)
    }
}
