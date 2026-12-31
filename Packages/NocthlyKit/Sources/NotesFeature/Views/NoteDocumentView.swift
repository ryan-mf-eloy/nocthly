import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// The open note: a page. It says something about itself only when it could not be saved, or belongs to a meeting.
struct NoteDocumentView: View {
    let model: NotesModel
    let document: NoteDocument
    let fontSize: Double
    @State private var meetingTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let failure = document.failure {
                NBanner(
                    L("Ainda não foi salva", "Not saved yet"), message: failure, kind: .danger,
                    actionTitle: L("Tentar de novo", "Try again")
                ) { document.retrySaving() }
                    .transition(.opacity)
            }
            if let meetingID = document.note.meetingID, let meetingTitle {
                MeetingLink(title: meetingTitle) { model.openMeeting(meetingID) }.transition(.opacity)
            } else if document.note.event != nil {
                NoteEventChip(model: model, document: document)
                    // Its sign lines up with the text.
                    .padding(.leading, -6)
            }
            NoteTextView(model: model, document: document, fontSize: fontSize)
                .overlay { AssistLayer(model: model, document: document) }
                // The text has its own small margin, for the caret.
                .padding(.horizontal, -NTheme.Space.xs)
        }
        .padding(.bottom, NTheme.Space.m)
        .nAnimation(.control, value: meetingTitle)
        .nAnimation(.control, value: document.failure)
        .nAnimation(.control, value: document.note.event)
        .task { document.assist.resume() }
        .task(id: document.note.meetingID) { meetingTitle = await model.meetingTitle(for: document.note.meetingID) }
        .task(id: model.focusRequest) { await focusEditorIfAsked() }
        .task(id: document.controller.isFocused) { await makeRoomIfWriting() }
    }

    private func focusEditorIfAsked() async {
        // The note before this one stays for a moment while it slides away.
        guard model.awaitsEditor, model.document === document, document.assist.stage != .asking else { return }
        document.controller.focus()
        // While the panel is still opening, its window does not have the keyboard yet and ignores the first try.
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        document.controller.focus()
        model.editorTookFocus()
    }

    /// Never while the person selects: the text would move away from the pointer.
    private func makeRoomIfWriting() async {
        guard document.controller.isFocused else { return }
        try? await Task.sleep(for: .milliseconds(300))
        if !Task.isCancelled, document.controller.selectedText.isEmpty { model.makeRoom() }
    }
}

/// Apart from the rest, because it is drawn again with every key.
private struct NoteTextView: View {
    let model: NotesModel
    @Bindable var document: NoteDocument
    let fontSize: Double

    var body: some View {
        MarkdownEditor(
            text: $document.editorText, controller: document.controller, fontSize: fontSize,
            placeholder: placeholder, titlesFirstLine: true, hooks: model.editorHooks
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(L("Texto da nota", "Note text"))
    }

    /// The first note of all explains the only thing there is to know.
    private var placeholder: String {
        model.hasList
            ? L("Comece a escrever", "Start writing")
            : L("A primeira linha vira o título", "The first line becomes the title")
    }
}

/// The meeting of the calendar it was written in. A note with none only has the sign, among the buttons.
struct NoteEventChip: View {
    let model: NotesModel
    let document: NoteDocument
    var isCompact = false

    var body: some View {
        NEventChip(
            document.note.event, beside: document.note.title, at: document.note.event?.start ?? document.note.createdAt, in: model.services,
            isCompact: isCompact, maximum: 260
        ) { model.link(to: $0) }
    }
}

/// Where the note came from, and the way there.
private struct MeetingLink: View {
    let title: String
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "waveform").font(NTheme.Fonts.symbol(11))
                Text(title).nText(.caption).lineLimit(1)
            }
            .foregroundStyle(isHovered ? NTheme.textPrimary : NTheme.textSecondary)
            .frame(minHeight: NTheme.minimumTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .nTooltip(L("Abrir a reunião", "Open the meeting"))
        .accessibilityHint(L("Abre a reunião de onde veio a nota", "Opens the meeting this note came from"))
    }
}
