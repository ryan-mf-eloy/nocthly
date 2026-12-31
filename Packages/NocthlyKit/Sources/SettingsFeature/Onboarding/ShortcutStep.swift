import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

/// Learning by doing: the keys on screen go down with the person's own, and pressing them all goes on.
struct ShortcutStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 0) {
            HoppingFace(mood: model.mood, hops: model.hops).padding(.top, NTheme.Space.xs)
            StepTitle(L("Eu moro aqui em cima.", "I live up here.")).padding(.top, NTheme.Space.s)
            Text(model.shortcutCaption)
                .nText(.caption, model.shortcutProblem == nil ? NTheme.textSecondary : NTheme.warning)
                .contentTransition(.opacity)
                .nAnimation(.control, value: model.shortcutCaption)
                .padding(.top, 2)
            keys.padding(.top, NTheme.Space.m)
            // Beside the keys it is about, and clear of the button below.
            CursorStays().padding(.top, NTheme.Space.s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await model.rehearse() }
    }

    private var keys: some View {
        NShortcutKeys(
            hotkey: .toggle, isComplete: model.isPressed, side: 48, store: model.hotkeys,
            preview: model.keysPreview.recording, previewHeld: model.keysPreview.held, onEvent: { model.recorder($0) }
        )
        .onHover { model.isPointingAtKeys = $0 }
    }
}

/// The promise that matters most, shown: a line being written somewhere else, whose caret goes on blinking.
private struct CursorStays: View {
    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            HStack(spacing: 3) {
                ForEach([14, 22, 10], id: \.self) { width in
                    Capsule().fill(NTheme.textPrimary.opacity(0.22)).frame(width: width, height: 3)
                }
                BlinkingCaret()
            }
            .accessibilityHidden(true)
            Text(L("Seu cursor fica aí.", "Your cursor stays put.")).nText(.caption, NTheme.textSecondary)
        }
        .frame(height: 16)
    }
}

/// It blinks for a while and then stays: nothing here moves for whoever left the panel open.
private struct BlinkingCaret: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isOn = true

    var body: some View {
        Capsule()
            .fill(NTheme.accentText)
            .frame(width: 1.5, height: 13)
            .opacity(isOn ? 1 : 0)
            .task {
                guard !reduceMotion else { return }
                for _ in 0..<30 {
                    do { try await Task.sleep(for: .milliseconds(530)) } catch { return }
                    withAnimation(.easeInOut(duration: 0.12)) { isOn.toggle() }
                }
            }
    }
}

/// Wakes up when it appears, and hops at good news.
private struct HoppingFace: View {
    let mood: NocthlyFace.Mood
    let hops: Int
    @State private var isAwake = false
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @Environment(\.onboardingSkipsWaking) private var skipsWaking

    var body: some View {
        NocthlyFace(mood: isAwake || skipsWaking || reduceMotion ? mood : .sleeping)
            .frame(width: 38, height: 36)
            .foregroundStyle(NTheme.textPrimary)
            .phaseAnimator([false, true], trigger: hops) { face, isUp in
                face
                    .offset(y: isUp && !reduceMotion ? -7 : 0)
                    .scaleEffect(x: 1, y: isUp && !reduceMotion ? 1.06 : 1, anchor: .bottom)
            } animation: { isUp in
                .spring(response: isUp ? 0.18 : 0.26, dampingFraction: isUp ? 0.7 : 0.5)
            }
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                isAwake = true
            }
            .accessibilityHidden(true)
    }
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
