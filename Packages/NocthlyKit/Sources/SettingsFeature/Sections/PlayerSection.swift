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
                NToggle(
                    SettingID.playerOfficial.title, detail: L("Sem navegadores nem outros apps", "Without browsers and other apps"),
                    isOn: $settings.settings.player.usesOnlyOfficialWays
                )
                .disabled(!isOn)
                .settingsLine()
                .setting(.playerOfficial)
                PlayerSourceRow(source: isOn ? source : .off, onPermission: openPermission).setting(.playerSource)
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

    var body: some View {
        SettingsRow(SettingID.playerSource.title, detail: warning, isWarning: true) {
            switch source {
            case nil: EmptyView()
            case .off: value(L("Desligado", "Off"))
            case .everyApp: value(L("Todos os apps", "Every app"))
            case .someApps: value(L("Música, Spotify, TV e outros", "Music, Spotify, TV and others"))
            case .denied: NButton(L("Abrir Ajustes do Sistema", "Open System Settings"), size: .small, action: onPermission)
            }
        }
        .nAnimation(.control, value: source)
    }

    private var warning: String? {
        switch source {
        case .denied: source?.problem
        case nil, .off, .everyApp, .someApps: nil
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).nText(.body, NTheme.textSecondary).transition(.opacity)
    }
}
