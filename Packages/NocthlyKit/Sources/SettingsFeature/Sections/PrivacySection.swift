import NocthlyCore
import NocthlyDesign
import SwiftUI

struct PrivacySection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        @Bindable var settings = model.settings
        @Bindable var stealth = model.stealth
        SettingsPage {
            SettingsGroup(L("Compartilhamento de tela", "Screen sharing")) {
                NToggle(
                    L("Ocultar o Nocthly", "Hide Nocthly"),
                    detail: L("Pede ao macOS para deixar o painel fora de capturas e chamadas. Não é uma garantia, por isso existe o teste.",
                              "Asks macOS to keep the panel out of captures and calls. It is not a guarantee, which is why there is a test."),
                    isOn: $stealth.isHidden
                )
                .settingsLine()
                StealthResult(stealth: model.stealth, permissions: model.permissions) { Task { await model.permissions.ask(.screenRecording) } }.settingsLine()
                NToggle(
                    L("Fechar quando uma chamada começar", "Close when a call starts"),
                    detail: L("O painel se recolhe sozinho", "The panel closes by itself"),
                    isOn: $settings.settings.privacy.collapsesWhenCallStarts
                )
                .settingsLine()
            }
            PermissionLines(services: model.services)
            AllowedToolsGroup(model: model)
            ErasureGroup(model: model)
        }
        .task { await model.permissions.refresh([.screenRecording]) }
        // Also right after it is allowed, which is when the test can run for the first time.
        .task(id: model.permissions.phase(of: .screenRecording)) {
            await model.stealth.load(canCapture: model.permissions.phase(of: .screenRecording).isGranted)
        }
        .task { await model.watchConnections() }
        .task { await model.erasure.load() }
        .task { await model.calls.watch() }
    }
}

/// What the self-test found, in the colour of the answer.
struct StealthResult: View {
    let stealth: StealthModel
    let permissions: PermissionCenter
    let onAllow: @MainActor () -> Void

    private var isWaitingForPermission: Bool {
        guard case .inconclusive = stealth.status else { return false }
        return permissions.isKnown(.screenRecording) && !permissions.phase(of: .screenRecording).isGranted
    }

    private var presentation: StealthPresentation { StealthPresentation(stealth.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                badge
                VStack(alignment: .leading, spacing: 3) {
                    Text(stealth.isRunning ? L("Testando…", "Testing…") : presentation.title).font(NTheme.Fonts.label)
                    CaptionText(message)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                button.layoutPriority(1)
            }
            if stealth.status != .off {
                CaptionText(StealthPresentation.caveat)
            }
        }
        .nAnimation(.control, value: stealth.isRunning)
        .nAnimation(.control, value: stealth.status)
    }

    private var message: String {
        if stealth.isRunning { return L("Capturando a tela para ver se o painel aparece.", "Capturing the screen to see whether the panel shows up.") }
        if isWaitingForPermission {
            return L("O teste precisa da permissão de Gravação de Tela.", "The test needs the Screen Recording permission.")
        }
        return presentation.message
    }

    private var badge: some View {
        ZStack {
            Circle().fill(color.opacity(0.16))
            if stealth.isRunning {
                NSpinner(size: 14, color: NTheme.textSecondary)
            } else {
                Image(systemName: presentation.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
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
            NPermissionButton(
                phase: permissions.phase(of: .screenRecording), subject: L("Teste de ocultação", "Hiding test"), onAllow: onAllow
            )
        } else {
            NButton(L("Testar", "Test"), size: .small) { Task { await stealth.run() } }
        }
    }
}

private struct AllowedToolsGroup: View {
    let model: SettingsModel

    var body: some View {
        let actions = model.allowedActions
        SettingsGroup(
            L("Ações que não pedem aprovação", "Actions that skip approval"),
            footer: actions.isEmpty ? nil : L("Ao remover, o Nocthly volta a perguntar antes.", "Remove one and Nocthly asks first again.")
        ) {
            if actions.isEmpty {
                Text(L("Nenhuma. O Nocthly pergunta antes de mudar qualquer coisa.", "None. Nocthly asks before it changes anything."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).settingsLine()
            } else {
                ForEach(actions) { row($0) }
            }
        }
        .nAnimation(.control, value: actions)
    }

    private func row(_ action: AllowedAction) -> some View {
        SettingsRow(action.title, detail: action.source) {
            NIconButton("xmark", label: L("Voltar a pedir aprovação", "Ask for approval again")) { model.stopAllowing(action) }
        } leading: {
            ServiceIcon(id: action.serviceID, name: action.source, size: 26).accessibilityHidden(true)
        }
    }
}

private struct ErasureGroup: View {
    @Bindable var model: SettingsModel

    private var erasure: ErasureModel { model.erasure }

    var body: some View {
        @Bindable var erasure = model.erasure
        let count = erasure.count ?? StoredDataCount()
        let scope = erasure.asking ?? .conversations
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            SettingsGroup(L("Apagar dados", "Erase data")) {
                ForEach(DataScope.allCases, id: \.self) { row($0) }
            }
            if let problem = erasure.problem { ProblemText(problem).padding(.horizontal, NTheme.Space.xs) }
        }
        .nConfirm(
            isPresented: $erasure.isAsking,
            title: ErasureText.question(scope, count),
            message: ErasureText.consequence(scope, count, isMirrored: model.settings.settings.notes.mirrorFolder != nil),
            confirmTitle: ErasureText.confirmation(scope), isDestructive: true
        ) {
            model.erase(scope)
        }
    }

    private func row(_ scope: DataScope) -> some View {
        let isBlocked = model.calls.isAssisting && (scope == .meetings || scope == .everything)
        return SettingsRow(ErasureText.title(of: scope), detail: detail(of: scope, isBlocked: isBlocked)) {
            NButton(
                L("Apagar", "Erase"), kind: scope == .everything ? .danger : .secondary, size: .small, isLoading: erasure.erasing == scope
            ) { erasure.asking = scope }
                .disabled(isBlocked || erasure.erasing != nil || (erasure.count?[scope] ?? 0) == 0)
                .accessibilityLabel(L("Apagar \(ErasureText.title(of: scope))", "Erase \(ErasureText.title(of: scope))"))
        }
    }

    private func detail(of scope: DataScope, isBlocked: Bool) -> String {
        if isBlocked { return L("Encerre a reunião em curso antes", "End the current meeting first") }
        return erasure.count.map { ErasureText.amount(scope, $0) } ?? L("Contando…", "Counting…")
    }
}
