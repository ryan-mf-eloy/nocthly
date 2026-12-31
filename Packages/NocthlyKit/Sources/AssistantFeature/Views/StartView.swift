import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Before the first question: what is worth asking now, or how to get an AI.
struct StartView: View {
    let thread: AssistantThread
    let session: AssistantSession
    @State private var suggestions: [Suggestion]?

    var body: some View {
        VStack(spacing: NTheme.Space.xl) {
            NocthlyFace(mood: .neutral)
                .foregroundStyle(NTheme.textPrimary)
                .frame(height: 38)
                .accessibilityHidden(true)
            if !session.models.canAnswer {
                setup
            } else if let suggestions {
                if suggestions.isEmpty { connect } else { grid(suggestions) }
            }
        }
        .padding(.horizontal, NTheme.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let now = session.now
            suggestions = Suggestion.make(from: await Suggestion.Facts(services: session.services, now: now), now: now)
        }
    }

    private func grid(_ suggestions: [Suggestion]) -> some View {
        Grid(horizontalSpacing: NTheme.Space.s, verticalSpacing: NTheme.Space.s) {
            ForEach(Array(stride(from: 0, to: suggestions.count, by: 2)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + 2, suggestions.count), id: \.self) { index in
                        SuggestionCard(suggestion: suggestions[index]) { ask(suggestions[index]) }.staggeredAppear(index: index)
                    }
                }
            }
        }
        .frame(maxWidth: 560)
    }

    private var setup: some View {
        message(
            L("Escolha uma IA para começar", "Choose an AI to start"),
            L("Use sua assinatura do Claude, ChatGPT ou Gemini, uma chave de API, ou o modelo da Apple.",
              "Use your Claude, ChatGPT or Gemini subscription, an API key, or Apple's model."),
            button: L("Abrir Ajustes", "Open Settings"), kind: .primary, route: .settings(.ai)
        )
    }

    private var connect: some View {
        message(
            L("Pergunte o que quiser", "Ask whatever you like"),
            L("Com seus serviços conectados, a resposta usa o que está neles.", "With your services connected, answers draw on what is in them."),
            button: L("Conectar serviços", "Connect services"), kind: .secondary, route: .connections
        )
    }

    private func message(_ title: String, _ text: String, button: String, kind: NButton.Kind, route: NotchRoute) -> some View {
        VStack(spacing: NTheme.Space.m) {
            VStack(spacing: NTheme.Space.xs) {
                Text(title).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary)
                Text(text).font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 380)
            NButton(button, kind: kind) { session.notch.send(.open(route)) }
        }
    }

    private func ask(_ suggestion: Suggestion) {
        session.accept(AssistantDraft(text: suggestion.question, context: AssistantContext(notes: suggestion.notes), sendsNow: true))
    }
}

private struct SuggestionCard: View {
    let suggestion: Suggestion
    let action: @MainActor () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NTheme.Space.m) {
                ServiceIcon(id: suggestion.iconID, name: suggestion.iconName, size: 26).accessibilityHidden(true)
                Text(suggestion.title)
                    .font(NTheme.Fonts.body)
                    .foregroundStyle(NTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, NTheme.Space.m)
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 58)
            .background(isHovered ? NTheme.surfaceActive : NTheme.surface, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}
