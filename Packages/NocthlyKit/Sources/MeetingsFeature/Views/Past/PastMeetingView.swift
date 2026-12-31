import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A finished meeting: its text on the left, what came out of it on the right.
struct PastMeetingView: View {
    let model: MeetingsModel
    let past: PastMeetingModel
    @State private var openShot: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            PastHeader(model: model, past: past)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .overlay {
            ShotViewer(
                shots: past.record?.shots ?? [], folder: past.folder, selection: $openShot, system: model.services.system
            ) { past.go(to: $0) }
        }
        .nAnimation(.control, value: openShot)
        .task { await past.follow() }
        .task { await past.followNotes() }
        .onDisappear { Task { await past.saveDraft() } }
    }

    @ViewBuilder
    private var content: some View {
        switch past.phase {
        case .loading: DelayedAppear { NSpinner(size: 20) }
        case .missing:
            NEmptyState(
                L("Esta reunião não está mais aqui", "This meeting is not here any more"), message: L("Ela pode ter sido apagada.", "It may have been deleted."),
                actionTitle: L("Ver reuniões", "See meetings"), action: { model.back() }
            )
        case .failed(let message):
            NEmptyState(
                L("Não foi possível abrir a reunião", "The meeting could not be opened"), message: message, symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again"), action: { Task { await past.load() } }
            )
        case .loaded: columns
        }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: NTheme.Space.l) {
            PastDocument(model: model, past: past) { openShot = $0.id }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Rectangle().fill(NTheme.line).frame(width: 1)
            PastSidebar(model: model, past: past).frame(width: 288)
        }
    }
}

private struct PastHeader: View {
    let model: MeetingsModel
    let past: PastMeetingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScreenHeader(gap: model.notch.notchSize.width) {
                BackButton { model.back() }
                if let meeting = past.meeting {
                    EditableTitle(title: MeetingText.title(of: meeting)) { title in Task { await past.rename(title) } }
                }
            } trailing: {
                if let meeting = past.meeting { actions(for: meeting) }
            }
            if let meeting = past.meeting {
                Text(MeetingText.details(of: meeting, clock: model.clock)).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    .lineLimit(1)
                    .padding(.leading, NTheme.minimumTarget + NTheme.Space.s)
            }
        }
    }

    @ViewBuilder
    private func actions(for meeting: Meeting) -> some View {
        if let noteID = past.noteID {
            NIconButton("note.text", label: L("Abrir a nota desta reunião", "Open this meeting's note")) {
                model.notch.send(.open(.notes(note: noteID)))
            }
        }
        if past.hasSummary {
            NButton(L("Copiar resumo", "Copy summary"), symbol: "doc.on.doc", kind: .primary, size: .small) { past.copySummary() }
        }
        NMenu(icon: "ellipsis", label: L("Mais ações", "More actions"), items: items(for: meeting))
    }

    private func items(for meeting: Meeting) -> [NMenuItem] {
        var items = [NMenuItem(L("Copiar tudo em Markdown", "Copy everything as Markdown"), symbol: "doc.plaintext") { past.copyDocument(clock: model.clock) }]
        if !past.rows.isEmpty {
            let title = past.hasSummary ? L("Refazer o resumo", "Rewrite the summary") : L("Escrever o resumo", "Write the summary")
            items.append(NMenuItem(title, symbol: "sparkles", isEnabled: !past.isSummarizing && !past.isEditing) {
                past.tab = .summary
                Task { await past.summarize() }
            })
        }
        items.append(.separator)
        items.append(NMenuItem(L("Apagar reunião", "Delete meeting"), symbol: "trash", isDestructive: true) { model.delete(meeting) })
        return items
    }
}

private struct PastSidebar: View {
    let model: MeetingsModel
    let past: PastMeetingModel

    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            SideScroll(newest: [past.ask.exchanges.last?.id]) {
                if !past.ask.exchanges.isEmpty {
                    ExchangeList(
                        model: past.ask, duration: past.length, onMoment: { past.go(to: $0) }, onOpen: { model.services.system.open($0) },
                        onCopy: copy, onContinue: { if let meeting = past.meeting { model.continueInAssistant($0, about: meeting) } }
                    )
                }
                InsightList(
                    model: past.insights, meetingTitle: past.meeting.map(MeetingText.title) ?? "", onMoment: { past.go(to: $0) }
                )
                if past.insights.all.isEmpty, past.ask.exchanges.isEmpty { hint }
            }
            AskBar(
                model: past.ask, placeholder: L("Pergunte sobre a reunião", "Ask about the meeting"),
                suggestion: L("O que ficou para mim?", "What is on me?")
            )
            .disabled(past.rows.isEmpty)
        }
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            Text(L("Nenhum insight", "No insights")).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
            Text(L("Nenhuma decisão, tarefa ou pergunta foi anotada nesta reunião.", "No decision, action item or question was noted in this meeting."))
                .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func copy(_ text: String) {
        model.services.system.copyToClipboard(text)
        model.toast = .done(L("Resposta copiada", "Answer copied"))
    }
}
