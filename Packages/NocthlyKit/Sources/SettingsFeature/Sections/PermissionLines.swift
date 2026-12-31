import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Every permission in a line: what it is for, where it stands and the one thing to do about it.
struct PermissionLines: View {
    let services: AppServices

    var body: some View {
        SettingsGroup(L("Permissões", "Permissions")) {
            ForEach(PermissionKind.allCases, id: \.self) { PermissionLine(kind: $0, services: services).settingsLine() }
        }
        .task { await services.permissionCenter.watch() }
    }
}

private struct PermissionLine: View {
    let kind: PermissionKind
    let services: AppServices

    private var center: PermissionCenter { services.permissionCenter }

    var body: some View {
        let phase = center.phase(of: kind)
        HStack(spacing: NTheme.Space.m) {
            Image(systemName: kind.symbol)
                .font(NTheme.Fonts.symbol(14))
                .foregroundStyle(phase.isGranted ? NTheme.textPrimary : NTheme.textSecondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                Text(kind.name).nText(.label, NTheme.textPrimary)
                Text(note(phase)).nText(.caption, NTheme.textSecondary).lineLimit(1).contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: NTheme.Space.s)
            if center.isKnown(kind) { action(phase) }
        }
        .nAnimation(.control, value: phase)
    }

    /// What it is for, until there is something to say about how it stands.
    private func note(_ phase: PermissionPhase) -> String { phase.isGranted ? kind.purpose : phase.words ?? kind.purpose }

    @ViewBuilder
    private func action(_ phase: PermissionPhase) -> some View {
        if phase.isGranted {
            HStack(spacing: NTheme.Space.xs) {
                NCheckmark(size: 13)
                NIconButton("arrow.up.right", label: L("Mudar nos Ajustes do Sistema", "Change in System Settings")) { center.openSettings(for: kind) }
            }
            .transition(.opacity)
        } else {
            NPermissionButton(
                phase: phase, subject: kind.name, onAllow: { Task { await center.ask(kind) } }, onReopen: { services.system.reopen() }
            )
            .transition(.opacity)
        }
    }
}
