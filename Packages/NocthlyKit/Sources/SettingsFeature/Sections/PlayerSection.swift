import NocthlyCore
import NocthlyDesign
import SwiftUI

struct PlayerSection: View {
    @Bindable var model: SettingsModel
    @State private var source: MediaSourceState?

    var body: some View {
        @Bindable var settings = model.settings
        let isOn = settings.settings.player.isEnabled
        SettingsPage {
            SettingsLines {
                NToggle(SettingID.player.title, isOn: $settings.settings.player.isEnabled)
                    .settingsLine()
                    .setting(.player)
                NToggle(SettingID.playerWhenClosed.title, isOn: $settings.settings.player.showsWhenClosed)
                    .disabled(!isOn)
                    .settingsLine()
                    .setting(.playerWhenClosed)
                NToggle(SettingID.playerTracks.title, isOn: $settings.settings.player.announcesTracks)
                    .disabled(!isOn)
                    .settingsLine()
                    .setting(.playerTracks)
                PlayerSourceRow(
                    source: isOn ? source : .off, onPermission: openPermission, onUpdate: { model.seek(.updates) }
                )
                .setting(.playerSource)
            }
        }
        .nAnimation(.control, value: isOn)
        .task { for await state in model.services.media.state() { source = state } }
    }

    private func openPermission() {
        if let page = MediaSourceState.automationSettings { model.services.system.open(page) }
    }
}

/// Which apps are heard now or, when something is in the way, what it is and the step that solves it.
private struct PlayerSourceRow: View {
    let source: MediaSourceState?
    let onPermission: @MainActor () -> Void
    let onUpdate: @MainActor () -> Void

    var body: some View {
        SettingsRow(SettingID.playerSource.title, detail: warning, isWarning: true) {
            switch source {
            case nil: EmptyView()
            case .off: value(L("Desligado", "Off"))
            case .everyApp: value(L("Todos os apps", "Every app"))
            case .someApps: value(L("Só Música e Spotify", "Only Music and Spotify"))
            case .denied: NButton(L("Abrir Ajustes do Sistema", "Open System Settings"), size: .small, action: onPermission)
            case .unavailable: NButton(SettingID.updates.title, size: .small, action: onUpdate)
            }
        }
        .nAnimation(.control, value: source)
    }

    private var warning: String? {
        switch source {
        case .denied, .unavailable: source?.problem
        case nil, .off, .everyApp, .someApps: nil
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).nText(.body, NTheme.textSecondary).transition(.opacity)
    }
}
