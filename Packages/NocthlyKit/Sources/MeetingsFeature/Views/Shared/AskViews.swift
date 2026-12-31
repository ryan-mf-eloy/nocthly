import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The line at the bottom to ask about the meeting, and the clock that brings the answers of before.
struct AskLine: View {
    let notch: NotchModel
    @Bindable var model: AskModel
    @Binding var showsHistory: Bool
    let hasHistory: Bool
    /// A question worth asking at any moment. Hidden once something was asked.
    let suggestion: String

    var body: some View {
        HStack(spacing: NTheme.Space.xs) {
            NTextField(L("Pergunte sobre a reunião", "Ask about the meeting"), text: $model.draft, symbol: "bubble.left", autofocus: true, onSubmit: send)
            if model.exchanges.isEmpty, model.draft.isEmpty {
                NButton(suggestion, kind: .ghost, size: .small) {
                    showsHistory = false
                    model.ask(suggestion)
                }
                .transition(.opacity)
            }
            if model.isWriting {
                NIconButton("stop.fill", label: L("Parar resposta", "Stop answering")) { model.stop() }.transition(.opacity)
            } else if model.canAsk {
                NIconButton("arrow.up", label: L("Perguntar", "Ask"), kind: .primary, action: send).transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
            if hasHistory || showsHistory {
                NIconButton("clock", label: L("Respostas anteriores", "Earlier answers"), isSelected: showsHistory) { showsHistory.toggle() }
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.bottom, NTheme.Space.m)
        .nAnimation(.control, value: model.canAsk)
        .nAnimation(.control, value: model.isWriting)
        .nAnimation(.control, value: hasHistory)
    }

    private func send() {
        guard model.canAsk else { return }
        showsHistory = false
        model.ask()
        notch.returnKeyboard()
    }
}
