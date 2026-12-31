import Accessibility
import NocthlyCore
import SwiftUI

/// The microphone of a field. One click and what is said appears there, another and it stays, to be read and sent. The
/// field takes the same `FieldDictation` as its `voice`.
public struct NDictationButton: View {
    private let voice: FieldDictation

    public init(_ voice: FieldDictation) { self.voice = voice }

    public var body: some View {
        if voice.isAvailable {
            HStack(spacing: 2) {
                if voice.isOn {
                    NIconButton("xmark", label: L("Descartar o que foi dito", "Discard what was said")) { voice.giveUp() }
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
                }
                Microphone(voice: voice)
            }
            .nAnimation(.control, value: voice.isOn)
        }
    }
}

private struct Microphone: View {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    let voice: FieldDictation

    private static let side = NTheme.minimumTarget

    var body: some View {
        StatefulButton(action: { voice.press() }) {
            ZStack {
                if voice.phase == .listening {
                    Waveform(level: max(voice.level, 0.08), bars: 5, color: NTheme.accentText, barWidth: 2, spacing: 1.5)
                        .frame(height: 14)
                        .transition(.opacity)
                } else {
                    Image(systemName: "mic").font(NTheme.Fonts.symbol(Self.side * 0.48)).transition(.opacity)
                }
            }
        } surface: { icon, state in
            icon
                .foregroundStyle(isLit || state.isHovered ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: Self.side, height: Self.side)
                .background(NTheme.textPrimary.opacity((isLit ? 0.12 : 0) + (state.isPressed ? 0.16 : state.isHovered ? 0.08 : 0)), in: Circle())
                .overlay { if case .preparing(let progress?) = voice.phase { ring(progress) } }
                .focusRing(state.isFocused, in: Circle())
                .contentShape(Circle())
                .scaleEffect(state.isPressed && !reduceMotion ? 0.9 : 1)
                .nAnimation(.press, value: state)
        }
        .nAnimation(.control, value: voice.phase)
        .nTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isLit ? .isSelected : [])
        .onChange(of: voice.phase == .listening) { _, isListening in
            if isListening { AccessibilityNotification.Announcement(L("Ouvindo", "Listening")).post() }
        }
    }

    /// From the click on, so that it answers at once. The bars come when the microphone is really open.
    private var isLit: Bool { voice.isOn && voice.phase != .settling }

    private var label: String { isLit ? L("Parar de ouvir", "Stop listening") : L("Falar em vez de digitar", "Speak instead of typing") }

    private func ring(_ progress: Double) -> some View {
        Circle()
            .trim(from: 0, to: min(max(progress, 0.02), 1))
            .stroke(NTheme.accentText, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(1)
            .nAnimation(.control, value: progress)
            .accessibilityHidden(true)
    }
}

/// Why the microphone of a field does not hear, and the way out. It draws nothing when all is well.
public struct NDictationNote: View {
    private let voice: FieldDictation
    private let services: AppServices
    private let notch: NotchModel

    public init(_ voice: FieldDictation, in services: AppServices, notch: NotchModel) {
        self.voice = voice
        self.services = services
        self.notch = notch
    }

    /// Whether there is something to say.
    public static func isNeeded(for voice: FieldDictation) -> Bool {
        if case .preparing(_?) = voice.phase { return true }
        return voice.problem != nil
    }

    public var body: some View {
        if case .preparing(let progress?) = voice.phase {
            NBanner(
                L("Baixando o idioma, só desta vez", "Downloading the language, just this once"),
                message: "\(Int((progress * 100).rounded()))%"
            )
        } else if voice.problem == .notAllowed {
            HStack(spacing: NTheme.Space.xs) {
                NPermissionPrompt(
                    symbol: PermissionKind.microphone.symbol, text: L("Falar em vez de digitar", "Speak instead of typing"),
                    phase: services.permissionCenter.phase(of: .microphone), onAllow: { voice.start() },
                    onReopen: { services.system.reopen() }
                )
                NIconButton("xmark", label: L("Fechar aviso", "Dismiss")) { voice.dismissProblem() }
            }
        } else if let problem = voice.problem {
            NBanner(
                problem.localizedDescription, kind: .warning,
                actionTitle: isAboutLanguage(problem) ? L("Escolher", "Choose") : L("Tentar de novo", "Try again"),
                action: {
                    guard isAboutLanguage(problem) else { return voice.start() }
                    voice.dismissProblem()
                    notch.send(.open(.settings(.meetings)))
                },
                onClose: { voice.dismissProblem() }
            )
        }
    }

    private func isAboutLanguage(_ problem: DictationProblem) -> Bool {
        if case .language = problem { true } else { false }
    }
}
