import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Before the first question: the face, awake, and what is worth asking now. Or how to get an AI.
struct StartView: View {
    let thread: AssistantThread
    let session: AssistantSession
    @State private var suggestions: [Suggestion] = []

    var body: some View {
        VStack(spacing: NTheme.Space.xxl) {
            NocthlyFace(mood: .neutral)
                .foregroundStyle(NTheme.textPrimary)
                .frame(height: 40)
                .accessibilityHidden(true)
            if !session.models.canAnswer {
                setup.transition(.opacity)
            } else if !suggestions.isEmpty {
                list.transition(.opacity)
            }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .nAnimation(.route, value: suggestions.isEmpty)
        .nAnimation(.route, value: session.models.canAnswer)
        .task {
            let now = session.now
            suggestions = Suggestion.make(from: await Suggestion.Facts(services: session.services, now: now), now: now)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                NRow(suggestion.title) { ask(suggestion) } leading: {
                    ServiceIcon(id: suggestion.iconID, name: suggestion.iconName, size: 16).frame(width: 18).accessibilityHidden(true)
                }
                .staggeredAppear(index: index)
            }
        }
        .frame(width: 400)
    }

    /// The marks say what can answer; one of them is probably already paid for.
    private var setup: some View {
        VStack(spacing: NTheme.Space.xl) {
            HStack(spacing: NTheme.Space.xxl) {
                ForEach([BackendID.claudeCLI, .codexCLI, .geminiAPI, .appleOnDevice], id: \.self) { backend in
                    VStack(spacing: NTheme.Space.s) {
                        ServiceIcon(id: backend.makerMark, name: backend.makerName, size: 24).accessibilityHidden(true)
                        Text(backend.makerName).nText(.caption, NTheme.textSecondary)
                    }
                }
            }
            NButton(L("Conectar uma IA", "Connect an AI"), kind: .primary) { session.notch.send(.open(.settings(.ai))) }
        }
    }

    private func ask(_ suggestion: Suggestion) {
        session.accept(AssistantDraft(text: suggestion.question, context: AssistantContext(notes: suggestion.notes), sendsNow: true))
        session.notch.returnKeyboard()
    }
}
