import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// The first run: three pages that move, over one button and the dots, which never do.
struct OnboardingView: View {
    let model: OnboardingModel
    @FocusState private var hasFocus: Bool

    var body: some View {
        let step = model.step
        NScreen(model.shared.notch, back: back) {
            if step != .abilities {
                NButton(L("Pular", "Skip"), kind: .ghost, size: .small) { model.skip() }.transition(.opacity)
            }
        } content: {
            VStack(spacing: 0) {
                NPages(step, depth: model.flow.index) { OnboardingPage(model: model, step: $0) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                OnboardingAction(model: model).frame(height: OnboardingLayout.action)
                NStepDots(count: OnboardingFlow.Step.allCases.count, current: model.flow.index)
                    .padding(.top, NTheme.Space.xl)
                    .padding(.bottom, NTheme.Space.xl)
            }
        }
        .nAnimation(.page, value: step)
        .focusable()
        .focused($hasFocus)
        .focusEffectDisabled()
        .onKeyPress(.escape) { model.goBack() ? .handled : .ignored }
        .onKeyPress(.return) {
            guard !isTyping else { return .ignored }
            model.act(on: step)
            return .handled
        }
        .onAppear {
            model.begin()
            hasFocus = !isTyping
        }
        .onChange(of: step) { hasFocus = true }
        // The field and the keys being recorded are gone when they end, and leave the focus with nobody.
        .onChange(of: isTyping) { _, isTyping in if !isTyping { hasFocus = true } }
    }

    private var back: NBack? {
        model.flow.canGoBack ? NBack(L("Voltar", "Back")) { model.goBack() } : nil
    }

    /// Return belongs to the field.
    private var isTyping: Bool { model.isRecording || (model.step == .ai && model.ai.isAskingForKey) }
}

nonisolated enum OnboardingLayout {
    /// The height of the row with the button, the same in every step: three clicks and the pointer never moves.
    static let action: CGFloat = 44
    static let title: CGFloat = 14
}

private struct OnboardingPage: View {
    let model: OnboardingModel
    let step: OnboardingFlow.Step

    var body: some View {
        switch step {
        case .shortcut: ShortcutStep(model: model)
        case .ai: AIStep(ai: model.ai, system: model.shared.services.system)
        case .abilities: AbilitiesStep(model: model)
        }
    }
}

/// The button of the step, or the line to paste a key in when that is what is missing.
private struct OnboardingAction: View {
    let model: OnboardingModel

    var body: some View {
        let step = model.step
        ZStack {
            if step == .ai, model.ai.isAskingForKey {
                KeyLine(ai: model.ai) { model.advance(from: .ai) }.transition(.floating)
            } else {
                NButton(model.actionTitle, kind: model.isActionPrimary ? .primary : .secondary, size: .large) { model.act(on: step) }
                    .transition(.floating)
            }
        }
        .nAnimation(.control, value: model.ai.isAskingForKey)
        .nAnimation(.control, value: model.isActionPrimary)
    }
}

/// The question of a step.
struct StepTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .nText(.display, NTheme.textPrimary)
            .lineLimit(1)
            .contentTransition(.opacity)
            .nAnimation(.control, value: text)
            .accessibilityAddTraits(.isHeader)
    }
}
