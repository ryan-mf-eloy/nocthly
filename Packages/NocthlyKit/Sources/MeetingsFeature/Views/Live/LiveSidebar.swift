import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The call to the person on top, then answers, then insights. The field to ask stays below.
struct LiveSidebar: View {
    let model: MeetingsModel
    let live: LiveMeetingModel

    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            SideScroll(newest: [live.call?.insight.id, live.ask.exchanges.last?.id]) {
                if let call = live.call {
                    CallCard(
                        call: call, onMoment: { live.go(to: $0) }, onOpen: { model.services.system.open($0) },
                        onCopy: { live.copy($0) }, onDismiss: { Task { await live.dismissCall() } }
                    )
                    .id(call.insight.id)
                    .transition(.opacity.combined(with: .offset(y: -10)))
                }
                if !live.ask.exchanges.isEmpty { exchanges }
                InsightList(
                    model: live.insights, meetingTitle: MeetingText.title(of: live.meeting), hidden: live.call?.insight.id,
                    onMoment: { live.go(to: $0) }
                )
                if isEmpty { hint }
            }
            AskBar(
                model: live.ask, placeholder: L("Pergunte sobre a reunião", "Ask about the meeting"), suggestion: L("O que perdi?", "What did I miss?")
            )
            .disabled(live.rows.isEmpty)
        }
        .nAnimation(.route, value: live.call?.insight.id)
    }

    private var exchanges: some View {
        ExchangeList(
            model: live.ask, duration: nil, onMoment: { live.go(to: $0) }, onOpen: { model.services.system.open($0) },
            onCopy: { live.copy($0) }, onContinue: { model.continueInAssistant($0, about: live.meeting) }
        )
    }

    private var isEmpty: Bool { live.call == nil && live.ask.exchanges.isEmpty && live.insights.all.isEmpty }

    private var hint: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            Text(L("Insights", "Insights")).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
            Text(hintText).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var hintText: String {
        model.settings.settings.meetings.liveInsights
            ? L("Decisões, tarefas e perguntas em aberto aparecem aqui durante a conversa.",
                "Decisions, action items and open questions show up here during the conversation.")
            : L("Os insights ao vivo estão desligados nos Ajustes. Você ainda pode perguntar.",
                "Live insights are off in Settings. You can still ask.")
    }
}

/// Someone called the person: the question, and an answer to say.
struct CallCard: View {
    let call: LiveMeetingModel.Call
    let onMoment: @MainActor (TimeInterval) -> Void
    let onOpen: @MainActor (URL) -> Void
    let onCopy: @MainActor (String) -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        NCard(tint: NTheme.accent, padding: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(spacing: NTheme.Space.xs) {
                    Text(L("Chamaram você", "You were called")).font(NTheme.Fonts.captionStrong).foregroundStyle(NTheme.accentText)
                    MinuteButton(time: call.insight.time) { onMoment(call.insight.time) }
                    Spacer(minLength: 0)
                    NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss)
                }
                Text(call.insight.text).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                ZStack(alignment: .topLeading) { answer }
            }
        }
        .nAnimation(.route, value: call.answer)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Chamaram você", "You were called"))
    }

    @ViewBuilder
    private var answer: some View {
        switch call.answer {
        case .searching:
            HStack(spacing: NTheme.Space.s) {
                NocthlyFace(mood: .thinking).frame(height: 14).foregroundStyle(NTheme.textPrimary)
                Text(L("Preparando uma sugestão…", "Preparing a suggestion…")).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        case .suggestion(let text):
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                MarkdownView(MinuteCitations.linked(text, duration: nil), onOpen: open)
                SourceList(sources: call.insight.sources)
                NButton(L("Copiar resposta", "Copy answer"), symbol: "doc.on.doc", size: .small) { onCopy(text) }
            }
            .transition(.opacity)
        case .unavailable(let reason):
            Text(reason).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
        }
    }

    private func open(_ url: URL) {
        if let time = MinuteCitations.time(in: url) { onMoment(time) } else { onOpen(url) }
    }
}
