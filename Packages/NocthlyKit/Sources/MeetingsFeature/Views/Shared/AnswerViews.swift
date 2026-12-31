import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What answers can do from here. The same for the live and the past view.
struct AnswerActions {
    let duration: TimeInterval?
    let onMoment: @MainActor (TimeInterval) -> Void
    let onOpen: @MainActor (URL) -> Void
    let onCopy: @MainActor (String) -> Void
    /// Goes on with the question in the assistant's screen.
    let onContinue: @MainActor (AskModel.Exchange) -> Void

    func open(_ url: URL) {
        if let time = MinuteCitations.time(in: url) { onMoment(time) } else { onOpen(url) }
    }
}

/// Someone asked the person something: what to say, large enough to be read in the middle of a sentence.
struct SuggestedAnswer: View {
    let call: LiveMeetingModel.Call
    let actions: AnswerActions
    let onDismiss: @MainActor () -> Void
    @State private var isHovered = false
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            header
            ZStack(alignment: .topLeading) { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.route, value: call.answer)
        .nAnimation(.press, value: isHovered)
        .copyFeedback(turn: copies, isCopied: $isCopied)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Chamaram você", "Your name came up"))
    }

    private var header: some View {
        HStack(spacing: 6) {
            switch call.answer {
            case .searching: NocthlyFace(mood: .thinking).frame(height: 12).foregroundStyle(NTheme.accentText)
            case .suggestion: Image(systemName: isCopied ? "checkmark" : "sparkles").font(NTheme.Fonts.symbol(12)).contentTransition(.symbolEffect(.replace))
            case .unavailable: Image(systemName: "person.wave.2").font(NTheme.Fonts.symbol(12))
            }
            Text(title).nText(.captionStrong).contentTransition(.opacity)
            Spacer(minLength: 0)
            if isHovered { NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss).transition(.opacity) }
        }
        .foregroundStyle(NTheme.accentText)
        .frame(height: NTheme.minimumTarget)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("Dispensar", "Dismiss"), onDismiss)
    }

    private var title: String {
        switch call.answer {
        case .searching: L("Buscando uma resposta", "Looking for an answer")
        case .suggestion: isCopied ? L("Copiado", "Copied") : L("Diga assim", "Say this")
        case .unavailable: L("Chamaram você", "Your name came up")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch call.answer {
        case .searching:
            Text(call.insight.text).nText(.heading, NTheme.textPrimary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .nShimmer()
                .transition(.opacity)
        case .suggestion(let answer):
            let spoken = SpokenAnswer(answer)
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                QuietButton {
                    actions.onCopy(spoken.text)
                    copies += 1
                } label: { _ in
                    Text(spoken.text)
                        // A long one is read in parts, so it does not have to be as large.
                        .nText(spoken.text.count > 260 ? .reading : .heading, NTheme.textPrimary)
                        .lineSpacing(3).multilineTextAlignment(.leading)
                        .contentTransition(.opacity)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityHint(L("Copia a resposta", "Copies the answer"))
                SourceList(sources: call.insight.sources, minutes: spoken.minutes, onMoment: actions.onMoment)
            }
            .transition(.opacity.combined(with: .offset(y: 6)))
        case .unavailable(let reason):
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                Text(call.insight.text).nText(.heading, NTheme.textPrimary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Text(reason).nText(.caption, NTheme.textSecondary)
            }
            .transition(.opacity)
        }
    }
}

/// Where an answer came from: marks of services, and minutes of the meeting.
struct SourceList: View {
    let sources: [String]
    var minutes: [TimeInterval] = []
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        let items = AnswerSource.parse(sources)
        if !items.isEmpty || !minutes.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        ServiceIcon(id: item.serviceID, name: item.service, size: 13).accessibilityHidden(true)
                        Text(item.title).nText(.caption, NTheme.textSecondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Fonte: \(item.service), \(item.title)", "Source: \(item.service), \(item.title)"))
                }
                if !minutes.isEmpty {
                    HStack(spacing: NTheme.Space.s) { ForEach(minutes.prefix(4), id: \.self) { time in MinuteButton(time: time) { onMoment(time) } } }
                }
            }
        }
    }
}

/// The answer to something the person asked here.
struct ExchangeAnswer: View {
    let exchange: AskModel.Exchange
    let actions: AnswerActions
    let onRetry: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(alignment: .top, spacing: NTheme.Space.xs) {
                Text(exchange.question).nText(.label, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    .nShimmer(exchange.state == .writing && exchange.answer.isEmpty)
                    .padding(.top, 6)
                Spacer(minLength: 0)
                if isHovered, exchange.state != .writing {
                    NIconButton("xmark", label: L("Dispensar", "Dismiss"), action: onDismiss).transition(.opacity)
                }
            }
            .frame(minHeight: NTheme.minimumTarget)
            if !exchange.answer.isEmpty {
                MarkdownView(
                    MinuteCitations.linked(exchange.answer, duration: actions.duration), isStreaming: exchange.state == .writing, onOpen: actions.open
                )
            }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.press, value: isHovered)
        .nAnimation(.control, value: exchange.state)
        .accessibilityAction(named: L("Dispensar", "Dismiss"), onDismiss)
    }

    @ViewBuilder
    private var footer: some View {
        switch exchange.state {
        case .writing:
            if exchange.answer.isEmpty { NocthlyFace(mood: .thinking).frame(height: 16).foregroundStyle(NTheme.textSecondary) }
        case .done: AnswerTools(exchange: exchange, actions: actions)
        case .stopped: again(L("Interrompida", "Interrupted"), color: NTheme.textSecondary)
        case .failed(let message): again(message, color: NTheme.danger)
        }
    }

    private func again(_ message: String, color: Color) -> some View {
        HStack(spacing: NTheme.Space.s) {
            Text(message).nText(.caption, color).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            NIconButton("arrow.clockwise", label: L("Tentar de novo", "Try again"), action: onRetry)
        }
    }
}

private struct AnswerTools: View {
    let exchange: AskModel.Exchange
    let actions: AnswerActions

    var body: some View {
        HStack(spacing: 0) {
            CopyButton(label: L("Copiar resposta", "Copy answer")) { actions.onCopy(exchange.answer) }
            NIconButton("arrow.up.right", label: L("Continuar no assistente", "Continue in the assistant")) { actions.onContinue(exchange) }
        }
        .padding(.leading, -7)
    }
}

/// The answers of before, the latest first.
struct AnswerHistory: View {
    let items: [AnswerItem]
    let actions: AnswerActions
    let onClose: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NSectionHeader(L("Respostas anteriores", "Earlier answers")) {
                NIconButton("xmark", label: L("Fechar", "Close"), action: onClose)
            }
            NScroll {
                LazyVStack(alignment: .leading, spacing: NTheme.Space.l) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in entry(item).staggeredAppear(index: index) }
                }
                .padding(.vertical, NTheme.Space.s)
            }
        }
    }

    private func entry(_ item: AnswerItem) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            Text(item.question).nText(.label, NTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if item.answer.isEmpty {
                Text(MeetingText.noAnswer).nText(.caption, NTheme.textTertiary)
            } else {
                MarkdownView(MinuteCitations.linked(item.answer, duration: actions.duration), onOpen: actions.open)
                SourceList(sources: item.sources, onMoment: actions.onMoment)
            }
            switch item.content {
            case .exchange(let exchange): if !exchange.answer.isEmpty { AnswerTools(exchange: exchange, actions: actions) }
            case .call: if !item.answer.isEmpty { CopyButton(label: L("Copiar resposta", "Copy answer")) { actions.onCopy(item.answer) }.padding(.leading, -7) }
            }
        }
    }
}
