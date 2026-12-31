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
                StealthResult(stealth: model.stealth, permissions: model.permissions) { act(on: .screenRecording) }.settingsLine()
                NToggle(
                    L("Fechar quando uma chamada começar", "Close when a call starts"),
                    detail: L("O painel se recolhe sozinho", "The panel closes by itself"),
                    isOn: $settings.settings.privacy.collapsesWhenCallStarts
                )
                .settingsLine()
            }
            PermissionsGroup(permissions: model.permissions, onAct: act)
            AllowedToolsGroup(model: model)
            ErasureGroup(model: model)
        }
        .task {
            await model.permissions.refresh()
            await model.stealth.load(canCapture: model.permissions.canCaptureScreen)
        }
        .task { await model.loadToolNames() }
        .task { await model.erasure.load() }
        .task { await model.calls.watch() }
        .task(id: model.permissions.waiting) { await model.permissions.followSystemSettings() }
    }

    private func act(on kind: PermissionKind) {
        Task { await model.whilePinned { await model.permissions.act(on: kind) } }
    }
}

/// What the self-test found, in the colour of the answer.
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
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                badge
                VStack(alignment: .leading, spacing: 3) {
                    Text(stealth.isRunning ? L("Testando…", "Testing…") : presentation.title).font(NTheme.Fonts.label)
                    CaptionText(message)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if !isNarrow { button.layoutPriority(1) }
            }
            if isNarrow { button }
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
            NButton(
                permissions.presentation(for: .screenRecording).actionTitle, size: .small,
                isLoading: permissions.requesting == .screenRecording, action: onAllow
            )
        } else {
            NButton(L("Testar", "Test"), size: .small) { Task { await stealth.run() } }
        }
    }
}

private struct PermissionsGroup: View {
    let permissions: PermissionsModel
    let onAct: @MainActor (PermissionKind) -> Void

    var body: some View {
        SettingsGroup(
            L("Permissões", "Permissions"),
            footer: L("Todas são opcionais e podem ser retiradas nos Ajustes do Sistema.", "All are optional and can be taken back in System Settings.")
        ) {
            ForEach(PermissionsModel.order, id: \.self) { kind in
                PermissionRow(kind: kind, permissions: permissions) { onAct(kind) }.settingsLine()
            }
        }
    }
}

/// A permission, why it is asked for, and its button.
struct PermissionRow: View {
    let kind: PermissionKind
    let permissions: PermissionsModel
    /// Leaves out what cannot be decided now, for the first run.
    var isCompact = false
    let onAct: @MainActor () -> Void

    var body: some View {
        let state = permissions.presentation(for: kind)
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: state.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(NTheme.textSecondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title).font(NTheme.Fonts.body)
                Text(state.reason).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                if !state.isGranted, let note = note {
                    Text(note).font(NTheme.Fonts.caption).foregroundStyle(isDenied ? NTheme.warning : NTheme.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityValue(state.status)
            Spacer(minLength: NTheme.Space.s)
            trailing(state).layoutPriority(1)
        }
        .nAnimation(.control, value: state)
    }

    private var isDenied: Bool { permissions.statuses[kind] == .denied }

    /// The state, when the button alone does not tell it.
    private var note: String? {
        switch permissions.statuses[kind] {
        case .denied, .unknown: permissions.presentation(for: kind).status
        case .granted, .notDetermined, nil: nil
        }
    }

    @ViewBuilder
    private func trailing(_ state: PermissionPresentation) -> some View {
        if state.isGranted {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                Text(state.status)
            }
            .font(NTheme.Fonts.caption)
            .foregroundStyle(NTheme.success)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
            .accessibilityHidden(true)
        } else if state.action != nil {
            if !isCompact || state.action == .request || isDenied {
                NButton(state.actionTitle, size: .small, isLoading: permissions.requesting == kind, action: onAct)
                    .accessibilityLabel("\(state.actionTitle): \(state.title)")
            }
        } else {
            NSpinner(size: 12, color: NTheme.textSecondary)
        }
    }
}

private struct AllowedToolsGroup: View {
    let model: SettingsModel

    var body: some View {
        let names = model.settings.settings.ai.alwaysAllowedTools
        SettingsGroup(
            L("Ações que não pedem aprovação", "Actions that skip approval"),
            footer: names.isEmpty ? nil : L("Ao remover, o Nocthly volta a perguntar antes.", "Remove one and Nocthly asks first again.")
        ) {
            if names.isEmpty {
                Text(L("Nenhuma. O Nocthly pergunta antes de mudar qualquer coisa.", "None. Nocthly asks before it changes anything."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary).settingsLine()
            } else {
                ForEach(names, id: \.self) { name in row(name) }
            }
        }
        .nAnimation(.control, value: names)
    }

    private func row(_ name: String) -> some View {
        let tool = model.toolNames[name]
        return SettingsRow(tool.title, detail: tool.source) {
            NIconButton("xmark", label: L("Voltar a pedir aprovação", "Ask for approval again")) { model.removeAlwaysAllowed(name) }
        } leading: {
            ServiceIcon(id: tool.serviceID, name: tool.source, size: 26).accessibilityHidden(true)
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
