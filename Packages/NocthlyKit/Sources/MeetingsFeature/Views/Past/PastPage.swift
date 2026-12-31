import NocthlyCore
import NocthlyDesign
import NocthlyEditor
import SwiftUI

/// Summary, transcript or images in the same place, and what came out of the meeting beside them.
struct PastPage: View {
    let model: MeetingsModel
    let past: PastMeetingModel

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ZStack(alignment: .top) { content }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if hasSide {
                PastSide(model: model, past: past)
                    .frame(width: 224)
                    .padding(.leading, NTheme.Space.l)
                    .padding(.trailing, NTheme.Space.inset)
                    .transition(.opacity)
            }
        }
        .nAnimation(.control, value: past.tab)
        .nAnimation(.control, value: hasSide)
    }

    @ViewBuilder
    private var content: some View {
        if past.isEditing {
            SummaryEditor(past: past).transition(.opacity)
        } else {
            switch past.tab {
            case .summary: SummaryPage(model: model, past: past).transition(.opacity)
            case .transcript: transcript.transition(.opacity)
            case .images:
                ShotStrip(shots: past.shots, width: 288) { past.go(to: $0) }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, NTheme.Space.m)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var transcript: some View {
        if past.rows.isEmpty {
            NEmptyState(L("Nada foi dito nesta reunião", "Nothing was said in this meeting"))
        } else {
            TranscriptList(
                rows: past.rows, query: past.query, destination: past.destination, people: TranscriptPeople(model.settings.settings, voices: past.voices), shots: past.shots
            )
        }
    }

    /// The images take the whole width, unless an answer was asked for there.
    private var hasSide: Bool {
        if past.isEditing { return false }
        if past.showsHistory || past.ask.latest != nil { return true }
        return past.tab != .images && !past.insights.found(PastSide.kinds).isEmpty
    }
}

private struct SummaryPage: View {
    let model: MeetingsModel
    let past: PastMeetingModel

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if let problem = past.summaryProblem {
                NBanner(
                    L("O resumo não foi escrito", "The summary was not written"), message: problem, kind: .danger,
                    actionTitle: L("Tentar de novo", "Try again"), action: { Task { await past.summarize() } }, onClose: { past.dismissSummaryProblem() }
                )
                .padding(.leading, NTheme.Space.inset)
            }
            if past.isSummarizing { writing }
            if past.hasSummary {
                reading
            } else if !past.isSummarizing {
                empty
            }
        }
        .nAnimation(.route, value: past.isSummarizing)
    }

    private var writing: some View {
        HStack(spacing: NTheme.Space.s) {
            NocthlyFace(mood: .thinking).frame(height: 14).foregroundStyle(NTheme.textPrimary)
            Text(L("Escrevendo o resumo", "Writing the summary")).nText(.body, NTheme.textSecondary).nShimmer()
        }
        .padding(.leading, NTheme.Space.inset)
        .padding(.top, NTheme.Space.s)
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }

    private var reading: some View {
        NScroll {
            MarkdownView(
                MinuteCitations.linked(past.reading, duration: past.length),
                onCopy: { model.services.system.copyToClipboard($0) }, onOpen: open
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, NTheme.Space.inset)
            .padding(.trailing, NTheme.Space.m)
            .padding(.vertical, NTheme.Space.s)
        }
        .opacity(past.isSummarizing ? 0.4 : 1)
    }

    @ViewBuilder
    private var empty: some View {
        if past.rows.isEmpty {
            NEmptyState(L("Nada foi dito nesta reunião", "Nothing was said in this meeting"))
        } else {
            NEmptyState(L("Ainda sem resumo", "No summary yet"), actionTitle: L("Escrever o resumo", "Write the summary")) {
                Task { await past.summarize() }
            }
        }
    }

    private func open(_ url: URL) {
        if let time = MinuteCitations.time(in: url) { past.go(to: time) } else { model.services.system.open(url) }
    }
}

/// The summary as text. It saves by itself.
private struct SummaryEditor: View {
    @Bindable var past: PastMeetingModel
    @State private var editor = EditorController()

    var body: some View {
        MarkdownEditor(text: $past.draft, controller: editor, fontSize: 13.5, placeholder: L("Escreva o resumo", "Write the summary"))
            .padding(.leading, NTheme.Space.inset - 4)
            .padding(.trailing, NTheme.Space.m)
            .padding(.bottom, NTheme.Space.m)
            .onExitCommand { Task { await past.finishEditing() } }
            .task { editor.focus() }
            .task(id: past.draft) {
                try? await Task.sleep(for: .milliseconds(800))
                if !Task.isCancelled { await past.saveDraft() }
            }
            .accessibilityLabel(L("Resumo", "Summary"))
    }
}

/// The answer that was asked for, then tasks with their boxes, decisions and what was left open.
private struct PastSide: View {
    let model: MeetingsModel
    let past: PastMeetingModel

    static let kinds: Set<MeetingInsight.Kind> = [.actionItem, .decision, .question, .fact]

    var body: some View {
        ZStack(alignment: .topLeading) {
            if past.showsHistory {
                AnswerHistory(items: past.history, actions: actions) { past.showsHistory = false }.transition(.opacity)
            } else {
                findings.transition(.opacity)
            }
        }
        .nAnimation(.control, value: past.showsHistory)
        .nAnimation(.route, value: past.ask.latest?.id)
    }

    private var actions: AnswerActions {
        AnswerActions(
            duration: past.length, onMoment: { past.go(to: $0) }, onOpen: { model.services.system.open($0) }, onCopy: { past.copy($0) },
            onContinue: { if let meeting = past.meeting { model.continueInAssistant($0, about: meeting) } }
        )
    }

    private var findings: some View {
        let groups = InsightGroup.build(past.insights.found(Self.kinds))
        return NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                if let exchange = past.ask.latest {
                    ExchangeAnswer(exchange: exchange, actions: actions, onRetry: { past.ask.retry(exchange.id) }, onDismiss: { past.ask.close() })
                        .transition(.opacity.combined(with: .offset(y: -10)))
                    if !groups.isEmpty { NDivider() }
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        NSectionHeader(group.title)
                        FindingList(
                            findings: group.insights, model: past.insights, meetingTitle: past.meeting.map(MeetingText.title) ?? "",
                            people: TranscriptPeople(model.settings.settings, voices: past.voices), onMoment: { past.go(to: $0) }
                        )
                    }
                }
            }
            .padding(.vertical, NTheme.Space.xs)
        }
    }
}
