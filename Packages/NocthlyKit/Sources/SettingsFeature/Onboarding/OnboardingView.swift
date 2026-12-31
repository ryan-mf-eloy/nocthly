import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The first run. One face goes through all the steps and reacts to what the person does.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    @FocusState private var hasFocus: Bool
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        // Fixed for this drawing: a key that arrives twice cannot jump over the next step.
        let step = model.step
        ZStack(alignment: .topLeading) {
            content
            OnboardingFace(model: model)
            VStack(spacing: 0) {
                topRow
                Spacer(minLength: 0)
                bottomRow
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .nAnimation(.route, value: model.step)
        .focusable()
        .focused($hasFocus)
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            model.askToSkip()
            return .handled
        }
        .onKeyPress(.return) {
            guard !model.isTyping else { return .ignored }
            model.advance(from: step)
            return .handled
        }
        .onExitCommand { model.askToSkip() }
        .task { hasFocus = true }
        .onAppear { model.begin() }
        .onChange(of: model.step) { hasFocus = true }
        .onChange(of: isKeyboardFree) { _, isFree in
            if isFree { hasFocus = true }
        }
        .nConfirm(
            isPresented: $model.isAskingToSkip,
            title: L("Pular a apresentação?", "Skip the introduction?"),
            message: L("Tudo já funciona com o padrão. Você pode voltar aqui em Ajustes > Sobre.",
                       "Everything already works with the defaults. You can come back here in Settings > About."),
            confirmTitle: L("Pular", "Skip"), cancelTitle: L("Continuar aqui", "Stay here")
        ) {
            model.skipAll()
        }
    }

    /// The question, the recorder and the key field are gone when they end, and leave the keyboard with nobody.
    private var isKeyboardFree: Bool { !model.isAskingToSkip && !model.isRecording && model.shared.providers.editing == nil }

    /// Beside the camera housing.
    private var topRow: some View {
        HStack {
            if model.flow.canGoBack {
                NIconButton("chevron.left", label: L("Voltar", "Back")) { model.goBack(from: model.step) }
                    .transition(.opacity)
            }
            Spacer()
            if model.step != .done {
                NButton(L("Pular tudo", "Skip all"), kind: .ghost, size: .small) { model.askToSkip() }
                    .transition(.opacity)
            }
        }
        .frame(height: max(model.shared.notch.notchSize.height, 32))
        .padding(.top, NTheme.Space.xs)
        .padding(.horizontal, OnboardingLayout.margin - 6)
    }

    private var bottomRow: some View {
        HStack {
            if let number = model.flow.number { StepDots(number: number, count: OnboardingFlow.counted.count).transition(.opacity) }
            Spacer()
            NButton(model.continueTitle, kind: model.isStepDone ? .primary : .secondary, size: .large) { model.advance(from: model.step) }
                .contentTransition(.opacity)
                .nAnimation(.control, value: model.isStepDone)
        }
        .frame(height: 40)
        .padding(.horizontal, OnboardingLayout.margin)
        .padding(.bottom, NTheme.Space.xl)
    }

    private var content: some View {
        ZStack {
            StepContent(model: model, step: model.step)
                .id(model.step)
                .transition(transition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: model.flow.isForward ? 32 : -32)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

nonisolated enum OnboardingLayout {
    static let size = NotchLayout.size(for: .onboarding)
    static let margin: CGFloat = 34
    static let textWidth: CGFloat = 226
    static let cardX: CGFloat = 290
    static let cardTop: CGFloat = 52
    static let bottom: CGFloat = 76
    static let largeFace: CGFloat = 116
    static let smallFace: CGFloat = 58
    static let largeCentre = CGPoint(x: size.width / 2, y: 134)
    static let smallCentre = CGPoint(x: margin + smallFace / 2, y: 92)
}

private struct StepDots: View {
    let number: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...count, id: \.self) { index in
                Capsule()
                    .fill(index <= number ? NTheme.textPrimary.opacity(index == number ? 1 : 0.5) : NTheme.surfacePressed)
                    .frame(width: index == number ? 20 : 6, height: 6)
            }
        }
        .nAnimation(.control, value: number)
        .accessibilityElement()
        .accessibilityLabel(L("Etapa \(number) de \(count)", "Step \(number) of \(count)"))
    }
}

/// The face, always the same one: it grows, shrinks and moves with the steps.
private struct OnboardingFace: View {
    let model: OnboardingModel
    @State private var isAwake = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @Environment(\.onboardingSkipsWaking) private var skipsWaking

    private var isLarge: Bool { model.step == .welcome || model.step == .done }

    var body: some View {
        let width = isLarge ? OnboardingLayout.largeFace : OnboardingLayout.smallFace
        ZStack {
            if isAwake || skipsWaking || reduceMotion {
                NocthlyFace(mood: model.mood)
            } else {
                WakingFace { isAwake = true }
            }
        }
        .frame(width: width, height: width * FaceView.designSize.height / FaceView.designSize.width)
        .phaseAnimator([false, true], trigger: model.hops) { face, isUp in
            face
                .offset(y: isUp && !reduceMotion ? -9 : 0)
                .scaleEffect(x: 1, y: isUp && !reduceMotion ? 1.05 : 1, anchor: .bottom)
        } animation: { isUp in
            .spring(response: isUp ? 0.2 : 0.36, dampingFraction: isUp ? 0.7 : 0.45)
        }
        .position(isLarge ? OnboardingLayout.largeCentre : OnboardingLayout.smallCentre)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Closed eyes, a peek, a doze, and then awake.
private struct WakingFace: View {
    let onAwake: @MainActor () -> Void
    @State private var openness: CGFloat = 0
    @State private var smile: CGFloat = 0.3

    var body: some View {
        FaceView(eyeOpenness: openness, smile: smile)
            .task {
                do {
                    for beat in Self.beats {
                        try await Task.sleep(for: .milliseconds(beat.wait))
                        withAnimation(.easeInOut(duration: beat.length)) {
                            openness = beat.openness
                            smile = beat.smile
                        }
                    }
                    try await Task.sleep(for: .milliseconds(420))
                    onAwake()
                } catch {
                    // The person moved on; the next face is already awake.
                }
            }
    }

    private static let beats: [(wait: Int, openness: CGFloat, smile: CGFloat, length: Double)] = [
        (420, 0.28, 0.3, 0.34), (620, 0, 0.3, 0.26), (420, 0.5, 0.5, 0.3), (380, 0.1, 0.5, 0.12), (150, 1.12, 1, 0.24), (320, 1, 1, 0.2),
    ]
}

private nonisolated struct SkipsWakingKey: EnvironmentKey {
    static let defaultValue = false
}

nonisolated extension EnvironmentValues {
    /// The face is awake from the start, for snapshots.
    var onboardingSkipsWaking: Bool {
        get { self[SkipsWakingKey.self] }
        set { self[SkipsWakingKey.self] = newValue }
    }
}
