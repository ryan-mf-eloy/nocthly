import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

struct GeneralSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            SettingsLines {
                shortcut
                others
                NToggle(
                    SettingID.opensWithPull.title,
                    detail: L("Dois dedos para baixo sobre ele", "Two fingers down over it"),
                    isOn: $settings.settings.general.opensWithPull
                )
                .settingsLine()
                .setting(.opensWithPull)
                SettingsRow(SettingID.language.title) {
                    NPicker(languages, selection: $settings.settings.general.language, label: SettingID.language.title)
                }
                .setting(.language)
                // A meeting has its own, chosen where it is.
                SettingsRow(SettingID.dictationLanguage.title) {
                    NPicker(
                        Self.spoken(current: settings.settings.meetings.locale), selection: $settings.settings.meetings.locale,
                        label: SettingID.dictationLanguage.title
                    )
                }
                .setting(.dictationLanguage)
                login
                SettingsRow(SettingID.screen.title) {
                    NSegmented(
                        [NOption(false, L("Do notch", "With the notch")), NOption(true, L("Do ponteiro", "With the pointer"))],
                        selection: $settings.settings.general.followsPointerScreen, label: SettingID.screen.title
                    )
                }
                .setting(.screen)
                NToggle(
                    SettingID.opensWithKeyboard.title,
                    detail: L("O teclado vem para cá ao abrir", "The keyboard comes here when it opens"),
                    isOn: $settings.settings.general.opensWithKeyboard
                )
                .settingsLine()
                .setting(.opensWithKeyboard)
                NToggle(SettingID.outsideClick.title, isOn: $settings.settings.general.closesOnOutsideClick)
                    .settingsLine()
                    .setting(.outsideClick)
            }
        }
    }

    private var languages: [NOption<AppLanguage?>] {
        [
            NOption(nil, L("Do sistema", "System")), NOption(.portuguese, "Português"), NOption(.english, "English"),
        ]
    }

    static func spoken(current: String?) -> [NOption<String?>] {
        [NOption(nil, L("Do sistema", "System"))] + SpokenLanguages.identifiers(with: current).map { NOption($0, SpokenLanguages.name(of: $0)) }
    }

    // MARK: Shortcuts

    private var shortcut: some View {
        let isMissing = model.hotkeys[.toggle] == nil, pulls = model.settings.settings.general.opensWithPull
        return SettingsRow(
            SettingID.mainShortcut.title,
            detail: isMissing
                ? pulls ? L("Sem ele, puxe o notch ou use o Spotlight.", "Without it, pull the notch or use Spotlight.")
                : L("Sem ele, só o Finder ou o Spotlight abrem.", "Without it, only Finder or Spotlight opens it.")
                : L("Clique nas teclas para trocar", "Click the keys to change them"),
            isWarning: isMissing
        ) {
            NShortcutRecorder(hotkey: .toggle, size: .medium, store: model.hotkeys, preview: model.recorderPreview)
        }
        .padding(.bottom, NTheme.Space.xs)
        .setting(.mainShortcut)
    }

    private var others: some View {
        let hotkeys = Hotkey.allCases.filter { $0 != .toggle }
        return SettingsFoldRow(title: SettingID.otherShortcuts.title, value: "\(hotkeys.count)", isOpen: $model.unfolded[isOpen: .shortcuts]) {
            ForEach(hotkeys, id: \.self) { hotkey in
                SettingsRow(hotkey.title) { NShortcutRecorder(hotkey: hotkey, store: model.hotkeys) }
            }
            if !Hotkey.allCases.allSatisfy(model.hotkeys.isDefault) {
                NButton(L("Restaurar padrões", "Restore defaults"), kind: .ghost, size: .small) { model.hotkeys.resetAll() }
                    // Its words end where the keys above do.
                    .padding(.trailing, -NTheme.Space.s)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .settingsLine()
            }
        }
        .setting(.otherShortcuts)
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 0) {
            NToggle(SettingID.openAtLogin.title, isOn: $model.launchesAtLogin)
            if let problem = model.loginProblem { ProblemText(problem) }
        }
        .settingsLine()
        .nAnimation(.control, value: model.loginProblem)
        .onAppear { model.readLaunchAtLogin() }
        .setting(.openAtLogin)
    }
}
