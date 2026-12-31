import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Whether other people can see Nocthly, which is what most people come here to know.
struct HidingGroup: View {
    @Bindable var model: SettingsModel
    let onAllow: @MainActor () -> Void

    var body: some View {
        @Bindable var settings = model.settings
        @Bindable var stealth = model.stealth
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            StealthResult(stealth: model.stealth, permissions: model.permissions, onAllow: onAllow).padding(.top, NTheme.Space.xs)
            SettingsLines {
                NToggle(SettingID.hiding.title, isOn: $stealth.isHidden).settingsLine().setting(.hiding)
                NToggle(SettingID.closesInCalls.title, isOn: $settings.settings.privacy.collapsesWhenCallStarts)
                    .settingsLine()
                    .setting(.closesInCalls)
            }
        }
    }
}

/// What the self-test found, in a large line with the colour of the answer. It never says more than what was measured.
struct StealthResult: View {
    let stealth: StealthModel
    let permissions: PermissionsModel
    /// Puts the button below the text, for the first run.
    var isNarrow = false
    let onAllow: @MainActor () -> Void

    private var isWaitingForPermission: Bool {
        guard case .inconclusive = stealth.status, let status = permissions.statuses[.screenRecording] else { return false }
        return status != .granted
    }

    private var presentation: StealthPresentation { StealthPresentation(stealth.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xs) {
            HStack(spacing: NTheme.Space.m) {
                NStatusDot(color, isLive: stealth.isRunning, label: "")
                    .accessibilityHidden(true)
                Text(stealth.isRunning ? L("Testando", "Testing") : presentation.title)
                    .nText(.heading, NTheme.textPrimary)
                    .contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: NTheme.Space.s)
                if !isNarrow { button.layoutPriority(1) }
            }
            .frame(minHeight: NTheme.minimumTarget)
            CaptionText(message).padding(.leading, 18)
            if isNarrow { button.padding(.leading, 18).padding(.top, NTheme.Space.xs) }
        }
        .nAnimation(.control, value: stealth.isRunning)
        .nAnimation(.control, value: stealth.status)
    }

    /// The limits of the test go with every result.
    private var message: String {
        if stealth.isRunning { return L("Capturando a tela para ver se o painel aparece.", "Capturing the screen to see whether the panel shows up.") }
        if isWaitingForPermission {
            return L("O teste precisa da permissão de Gravação de Tela.", "The test needs the Screen Recording permission.")
        }
        if presentation.tone == .off { return presentation.message }
        return [presentation.message, StealthPresentation.caveat].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var color: Color {
        if stealth.isRunning { return NTheme.textPrimary }
        return switch presentation.tone {
        case .good: NTheme.success
        case .warning: NTheme.warning
        case .unknown, .off: NTheme.textSecondary
        }
    }

    @ViewBuilder
    private var button: some View {
        if stealth.isRunning || stealth.status == .off {
            EmptyView()
        } else if isWaitingForPermission {
            NButton(
                permissions.presentation(for: .screenRecording).actionTitle, size: .small,
                isLoading: permissions.requesting == .screenRecording, action: onAllow
            )
        } else {
            NButton(L("Testar", "Test"), size: .small) { Task { await stealth.run() } }
        }
    }
}
