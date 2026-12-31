import AppKit
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Who can think for Nocthly. The app has already looked, so most people only confirm.
struct AIStep: View {
    let ai: OnboardingAI
    let system: any SystemActions

    var body: some View {
        VStack(spacing: 0) {
            StepTitle(title).padding(.top, OnboardingLayout.title)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(ai.makers.enumerated()), id: \.element) { index, maker in MakerMark(maker: maker, index: index, ai: ai) }
            }
            .padding(.top, NTheme.Space.xl)
            Spacer(minLength: 0)
            KeyHelp(ai: ai, system: system).frame(height: NTheme.minimumTarget)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await ai.look() }
        .task(id: ai.signingIn) { await ai.watchSignIn() }
    }

    private var title: String {
        if ai.isAskingWhose { return L("De quem é esta chave?", "Whose key is this?") }
        if ai.isLooking { return L("Procurando sua IA.", "Looking for your AI.") }
        guard let best = ai.best, case .ready(let way) = ai.state(of: best) else {
            return L("Não encontrei uma IA neste Mac.", "I found no AI on this Mac.")
        }
        if best == .mac { return L("Seu Mac já tem uma IA.", "Your Mac already has an AI.") }
        return way == best.key
            ? L("O \(best.name) está pronto.", "\(best.name) is ready.")
            : L("Encontrei o \(best.name) neste Mac.", "I found \(best.name) on this Mac.")
    }
}

/// One maker: it breathes while it is looked for, and gets a tick when it is ready to use.
private struct MakerMark: View {
    let maker: OnboardingAI.Maker
    let index: Int
    let ai: OnboardingAI
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

    var body: some View {
        let state = ai.state(of: maker)
        Button { ai.point(at: maker) } label: {
            VStack(spacing: 0) {
                logo(state)
                Text(maker.name).nText(.label, isLit(state) ? NTheme.textPrimary : NTheme.textSecondary).padding(.top, 10)
                Text(words(state)).nText(.caption, NTheme.textSecondary).contentTransition(.opacity).padding(.top, 2)
            }
            .frame(width: 128)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .focusRing(isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.popover, style: .continuous))
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(NMotion.hover, value: isHovered)
        .nAnimation(.control, value: state)
        .nAnimation(.control, value: ai.best)
        .nAnimation(.control, value: ai.opened)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(maker.name)
        .accessibilityValue(words(state))
        .accessibilityAddTraits(ai.best == maker ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { ai.point(at: maker) }
    }

    private func logo(_ state: OnboardingAI.State) -> some View {
        ServiceIcon(id: maker.mark, name: maker.name, size: 40)
            .opacity(isLit(state) || isHovered ? 1 : 0.38)
            .modifier(Breathing(isActive: state == .looking || ai.saving == maker, delay: Double(index) * 0.16))
            .scaleEffect(isHovered && !reduceMotion ? 1.05 : 1)
            .overlay(alignment: .bottomTrailing) {
                if state.isReady { ReadyBadge().offset(x: 5, y: 3).transition(.scale(scale: 0.4).combined(with: .opacity)) }
            }
            // One after another, also when everybody answers at the same time.
            .animation(NMotion.control.animation(reduced: reduceMotion).delay(Double(index) * 0.13), value: state.isReady)
    }

    /// Whose name is on the button, or whose key is being asked for.
    private func isLit(_ state: OnboardingAI.State) -> Bool {
        if ai.isAskingWhose { return maker.key != nil }
        if let opened = ai.opened { return opened == maker }
        return state == .looking || ai.best == maker
    }

    private func words(_ state: OnboardingAI.State) -> String {
        if ai.saving == maker { return L("testando", "checking") }
        return switch state {
        case .looking: L("procurando", "looking")
        case .ready(let way):
            // Who pays for it, which is worth knowing before choosing.
            if maker == .mac { L("funciona sem internet", "works offline") } else if way == maker.key { L("sua chave", "your key") } else { L("sua assinatura", "your subscription") }
        case .needsKey: L("colar chave", "paste a key")
        case .unavailable: L("indisponível", "unavailable")
        }
    }
}

private struct ReadyBadge: View {
    var body: some View {
        NCheckmark(size: 9, color: NTheme.textOnLight)
            .frame(width: 15, height: 15)
            .background(NTheme.success, in: Circle())
            // Cuts itself out of the logo below.
            .padding(2)
            .background(NTheme.panel, in: Circle())
    }
}

/// Comes and goes softly while something is on its way.
private struct Breathing: ViewModifier {
    @Environment(\.nocthlyReduceMotion) private var reduceMotion
    @State private var isOut = false
    let isActive: Bool
    let delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(isActive && !isOut ? 0.4 : 1)
            .animation(
                isActive && !reduceMotion ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true).delay(delay) : NMotion.fade,
                value: isOut
            )
            .nAnimation(.control, value: isActive)
            .onChange(of: isActive, initial: true) { _, isActive in isOut = isActive && !reduceMotion }
            .onDisappear { isOut = false }
    }
}

// MARK: - Key

/// One line for any key. A pasted one is recognised, kept and tried by itself.
struct KeyLine: View {
    @Bindable var ai: OnboardingAI
    let onLater: @MainActor () -> Void

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            NSecureField(placeholder, text: $ai.key, size: .large, autofocus: true) { Task { await ai.submit() } }
                .frame(width: 300)
            if ai.key.isEmpty {
                NButton(L("Colar", "Paste"), action: paste)
            } else {
                NButton(L("Usar", "Use"), kind: .primary, isLoading: ai.saving != nil) { Task { await ai.submit() } }
            }
            if ai.opened == nil {
                NButton(L("Agora não", "Not now"), kind: .ghost, action: onLater)
            } else {
                NIconButton("xmark", label: L("Fechar", "Close")) { ai.closeKey() }
            }
        }
        .nAnimation(.control, value: ai.key.isEmpty)
        .onChange(of: ai.key) { old, _ in ai.keyChanged(from: old) }
    }

    private var placeholder: String {
        ai.opened.map { L("Cole sua chave do \($0.name)", "Paste your \($0.name) key") }
            ?? L("Cole uma chave de API", "Paste an API key")
    }

    /// Only by this click. The clipboard is never looked at before it.
    private func paste() {
        if let text = NSPasteboard.general.string(forType: .string) { ai.key = text }
    }
}

/// What went wrong with the key, or where to get what is missing.
private struct KeyHelp: View {
    let ai: OnboardingAI
    let system: any SystemActions

    var body: some View {
        ZStack {
            if let problem = ai.problem {
                Text(problem).nText(.caption, NTheme.warning).lineLimit(2).multilineTextAlignment(.center).transition(.opacity)
            } else if ai.signingIn != nil {
                HStack(spacing: NTheme.Space.s) {
                    NSpinner(size: 12, color: NTheme.textSecondary)
                    Text(L("Comando copiado. Cole no Terminal e entre.", "Command copied. Paste it in Terminal and sign in."))
                        .nText(.caption, NTheme.textSecondary)
                }
                .transition(.opacity)
            } else if let opened = ai.opened {
                HStack(spacing: 0) {
                    if let page = opened.key?.keyPage {
                        NButton(L("Criar uma chave", "Create a key"), symbol: "arrow.up.right", kind: .ghost, size: .small) { system.open(page) }
                            .fixedSize()
                    }
                    if let login = ai.login {
                        NButton(L("Usar minha assinatura", "Use my subscription"), symbol: "terminal", kind: .ghost, size: .small) {
                            system.copyToClipboard(login)
                            system.open(SettingsModel.terminal)
                            ai.startSignIn()
                        }
                        .fixedSize()
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: 480)
        .nAnimation(.control, value: ai.problem)
        .nAnimation(.control, value: ai.opened)
        .nAnimation(.control, value: ai.signingIn)
    }
}
