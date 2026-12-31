import NocthlyCore
import NocthlyDesign
import SwiftUI

struct PrivacySection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        SettingsPage {
            HidingGroup(model: model) { act(on: .screenRecording) }
            DataFlow(model: model).setting(.dataFlow)
            PermissionsGroup(permissions: model.permissions, onAct: act).setting(.permissions)
            SettingsLines {
                AllowedTools(model: model).setting(.allowedTools)
                ErasureFold(model: model).setting(.erasure)
            }
            AppFooter(model: model)
        }
        .task {
            await model.permissions.refresh()
            await model.stealth.load(canCapture: model.permissions.canCaptureScreen)
        }
        .task { await model.watchConnections() }
        .task { await model.erasure.load() }
        .task { await model.calls.watch() }
        .task { await model.storage.load() }
        .task(id: model.permissions.waiting) { await model.permissions.followSystemSettings() }
    }

    private func act(on kind: PermissionKind) {
        Task { await model.whilePinned { await model.permissions.act(on: kind) } }
    }
}

// MARK: - Permissions

struct PermissionsGroup: View {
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
