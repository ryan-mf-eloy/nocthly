import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// Summary, transcript or images of a finished meeting.
struct PastDocument: View {
    let model: MeetingsModel
    @Bindable var past: PastMeetingModel
    let onOpenShot: @MainActor (MeetingShot) -> Void
    @State private var isDiscarding = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(spacing: NTheme.Space.s) {
                NSegmented(tabs, selection: $past.tab, label: L("Parte da reunião", "Part of the meeting"))
                Spacer(minLength: 0)
                if past.tab == .summary { summaryActions }
            }
            .frame(minHeight: NTheme.minimumTarget)
            ZStack(alignment: .top) { content }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .nConfirm(
            isPresented: $isDiscarding, title: L("Descartar as alterações?", "Discard the changes?"),
            message: L("O resumo volta a ser como era.", "The summary goes back to what it was."),
            confirmTitle: L("Descartar", "Discard"), isDestructive: true
        ) { past.cancelEditing() }
        .nAnimation(.control, value: past.tab)
        .nAnimation(.control, value: past.isEditing)
    }

    private var tabs: [NOption<PastMeetingModel.Tab>] {
        var tabs = [NOption(PastMeetingModel.Tab.summary, L("Resumo", "Summary")), NOption(.transcript, L("Transcrição", "Transcript"))]
        if past.record?.shots.isEmpty == false { tabs.append(NOption(.images, L("Imagens", "Images"))) }
        return tabs
    }

    @ViewBuilder
    private var summaryActions: some View {
        if past.isEditing {
            // Beside the three tabs there is no room for another word.
            NIconButton("xmark", label: L("Cancelar a edição", "Cancel editing"), action: cancel)
            NButton(L("Salvar", "Save"), kind: .primary, size: .small) { Task { await past.saveDraft() } }
                .keyboardShortcut("s")
        } else if past.hasSummary, !past.isSummarizing {
            NIconButton("pencil", label: L("Editar resumo", "Edit summary")) { past.beginEditing() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch past.tab {
        case .summary: SummaryPage(model: model, past: past, onCancel: cancel).transition(.opacity)
        case .transcript: TranscriptPage(past: past, onOpenShot: onOpenShot).transition(.opacity)
        case .images: ImagesPage(past: past, onOpenShot: onOpenShot).transition(.opacity)
        }
    }

    private func cancel() {
        if past.hasUnsavedEdits { isDiscarding = true } else { past.cancelEditing() }
    }
}

private struct SummaryPage: View {
    let model: MeetingsModel
    @Bindable var past: PastMeetingModel
    let onCancel: @MainActor () -> Void
    @State private var editor = EditorController()

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            if let problem = past.summaryProblem {
                NBanner(
                    L("O resumo não foi escrito", "The summary was not written"), message: problem, kind: .danger,
                    actionTitle: L("Tentar de novo", "Try again"), action: { Task { await past.summarize() } }, onClose: { past.dismissSummaryProblem() }
                )
            }
            if past.isSummarizing { writing }
            if past.isEditing {
                editing
            } else if past.hasSummary {
                reading
            } else if !past.isSummarizing {
                empty
            }
        }
        .nAnimation(.route, value: past.isSummarizing)
    }

    private var writing: some View {
        HStack(spacing: NTheme.Space.s) {
            NocthlyFace(mood: .thinking).frame(height: 16).foregroundStyle(NTheme.textPrimary)
            Text(L("Escrevendo o resumo…", "Writing the summary…")).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }

    private var editing: some View {
        MarkdownEditor(text: $past.draft, controller: editor, fontSize: 14, placeholder: L("Escreva o resumo", "Write the summary"))
            .onExitCommand(perform: onCancel)
            .task { editor.focus() }
            .accessibilityLabel(L("Resumo", "Summary"))
    }

    private var reading: some View {
        NScroll {
            MarkdownView(
                MinuteCitations.linked(past.meeting?.summary ?? "", duration: past.length),
                onCopy: { model.services.system.copyToClipboard($0) }, onOpen: open
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.l)
        }
        .opacity(past.isSummarizing ? 0.45 : 1)
    }

    @ViewBuilder
    private var empty: some View {
        if past.rows.isEmpty {
            NEmptyState(L("Nada foi dito nesta reunião", "Nothing was said in this meeting"))
        } else {
            NEmptyState(
                L("Ainda sem resumo", "No summary yet"), message: L("O Nocthly escreve a partir da transcrição.", "Nocthly writes it from the transcript."),
                actionTitle: L("Escrever o resumo", "Write the summary"), action: { Task { await past.summarize() } }
            )
        }
    }

    private func open(_ url: URL) {
        if let time = MinuteCitations.time(in: url) { past.go(to: time) } else { model.services.system.open(url) }
    }
}

private struct TranscriptPage: View {
    @Bindable var past: PastMeetingModel
    let onOpenShot: @MainActor (MeetingShot) -> Void

    var body: some View {
        if past.rows.isEmpty {
            NEmptyState(L("Sem transcrição", "No transcript"), message: L("Nada foi dito nesta reunião.", "Nothing was said in this meeting."))
        } else {
            VStack(spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.xs) {
                    NSearchField(
                        L("Buscar na transcrição", "Search the transcript"), text: $past.query, onMove: { past.moveMatch(by: $0) },
                        onSubmit: { past.moveMatch(by: 1) }
                    )
                    if !past.query.trimmingCharacters(in: .whitespaces).isEmpty { matches }
                }
                TranscriptList(rows: past.rows, query: past.query, destination: past.destination, folder: past.folder, onOpenShot: onOpenShot)
            }
        }
    }

    @ViewBuilder
    private var matches: some View {
        Text(count).font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary).fixedSize()
            .padding(.horizontal, NTheme.Space.xs)
        NIconButton("chevron.up", label: L("Resultado anterior", "Previous match")) { past.moveMatch(by: -1) }.disabled(past.matches.isEmpty)
        NIconButton("chevron.down", label: L("Próximo resultado", "Next match")) { past.moveMatch(by: 1) }.disabled(past.matches.isEmpty)
    }

    private var count: String {
        guard let current = past.currentMatch else { return L("Nada", "None") }
        return L("\(current + 1) de \(past.matches.count)", "\(current + 1) of \(past.matches.count)")
    }
}

/// Images of the screen in the order they were taken.
private struct ImagesPage: View {
    let past: PastMeetingModel
    let onOpenShot: @MainActor (MeetingShot) -> Void

    var body: some View {
        NScroll {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 176), spacing: NTheme.Space.m)], alignment: .leading, spacing: NTheme.Space.l) {
                ForEach(past.record?.shots ?? []) { shot in
                    VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                        ShotThumbnail(shot: shot, folder: past.folder) { onOpenShot(shot) }
                        HStack(spacing: NTheme.Space.xs) {
                            MinuteButton(time: shot.time) { past.go(to: shot.time) }
                            Text(shot.recognizedText.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                                .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                        }
                    }
                }
            }
            .padding(.bottom, NTheme.Space.l)
        }
    }
}
