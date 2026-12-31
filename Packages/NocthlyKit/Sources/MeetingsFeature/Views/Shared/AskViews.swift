import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The questions asked about this meeting, the latest first.
struct ExchangeList: View {
    let model: AskModel
    let duration: TimeInterval?
    let onMoment: @MainActor (TimeInterval) -> Void
    let onOpen: @MainActor (URL) -> Void
    let onCopy: @MainActor (String) -> Void
    /// Goes on with the question in the assistant's screen.
    let onContinue: @MainActor (AskModel.Exchange) -> Void

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            ForEach(model.exchanges.reversed()) { exchange in
                ExchangeCard(
                    exchange: exchange, duration: duration,
                    onOpen: { url in
                        if let time = MinuteCitations.time(in: url) { onMoment(time) } else { onOpen(url) }
                    },
                    onCopy: { onCopy(exchange.answer) }, onContinue: { onContinue(exchange) },
                    onRetry: { model.retry(exchange.id) }, onRemove: { model.remove(exchange.id) }
                )
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .nAnimation(.route, value: model.exchanges.map(\.id))
    }
}

private struct ExchangeCard: View {
    let exchange: AskModel.Exchange
    let duration: TimeInterval?
    let onOpen: @MainActor (URL) -> Void
    let onCopy: @MainActor () -> Void
    let onContinue: @MainActor () -> Void
    let onRetry: @MainActor () -> Void
    let onRemove: @MainActor () -> Void

    var body: some View {
        NCard(padding: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(alignment: .top, spacing: NTheme.Space.xs) {
                    Text(exchange.question).font(NTheme.Fonts.headline).foregroundStyle(NTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 5)
                    Spacer(minLength: 0)
                    NIconButton("xmark", label: L("Remover resposta", "Remove answer"), action: onRemove)
                }
                answer
                footer
            }
        }
    }

    @ViewBuilder
    private var answer: some View {
        if !exchange.answer.isEmpty {
            MarkdownView(
                MinuteCitations.linked(exchange.answer, duration: duration), isStreaming: exchange.state == .writing, onOpen: onOpen
            )
        } else if exchange.state == .writing {
            HStack(spacing: NTheme.Space.s) {
                NocthlyFace(mood: .thinking).frame(height: 14).foregroundStyle(NTheme.textPrimary)
                Text(L("Procurando na reunião…", "Looking through the meeting…")).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch exchange.state {
        case .writing: EmptyView()
        case .done:
            HStack(spacing: 0) {
                NIconButton("doc.on.doc", label: L("Copiar resposta", "Copy answer"), action: onCopy)
                NIconButton("arrow.up.right", label: L("Continuar no assistente", "Continue in the assistant"), action: onContinue)
            }
            .padding(.leading, -6)
        case .stopped: again(L("Resposta interrompida.", "Answer interrupted."), color: NTheme.textSecondary)
        case .failed(let message): again(message, color: NTheme.danger)
        }
    }

    private func again(_ message: String, color: Color) -> some View {
        HStack(alignment: .center, spacing: NTheme.Space.s) {
            Text(message).font(NTheme.Fonts.caption).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            NButton(L("Tentar de novo", "Try again"), size: .small, action: onRetry)
        }
    }
}

/// The field to ask, ready to type in, with one ready question for a click.
struct AskBar: View {
    @Bindable var model: AskModel
    let placeholder: String
    /// A question worth asking at any moment. Hidden once something was asked.
    let suggestion: String

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            if model.exchanges.isEmpty, model.draft.isEmpty {
                NButton(suggestion, symbol: "sparkles", size: .small) { model.ask(suggestion) }
                    .transition(.opacity)
            }
            HStack(spacing: NTheme.Space.s) {
                NTextField(placeholder, text: $model.draft, autofocus: true) { model.ask() }
                if model.isWriting {
                    NIconButton("stop.fill", label: L("Parar resposta", "Stop answering"), kind: .surface, side: 32) { model.stop() }
                } else {
                    NIconButton("arrow.up", label: L("Perguntar", "Ask"), kind: model.canAsk ? .primary : .surface, side: 32) { model.ask() }
                        .disabled(!model.canAsk)
                }
            }
        }
        .nAnimation(.control, value: model.exchanges.isEmpty && model.draft.isEmpty)
    }
}
