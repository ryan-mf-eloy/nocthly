import NocthlyCore
import NocthlyDesign
import NocthlyShortcuts
import SwiftUI

struct GeneralSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            SettingsGroup {
                SettingsRow(L("Idioma", "Language")) {
                    NPicker(languages, selection: $settings.settings.general.language, label: L("Idioma", "Language"))
                }
                login
                SettingsRow(L("Tela", "Screen"), detail: L("Onde o Nocthly aparece", "Where Nocthly shows up")) {
                    NSegmented(
                        [NOption(false, L("Com o notch", "With the notch")), NOption(true, L("Com o ponteiro", "With the pointer"))],
                        selection: $settings.settings.general.followsPointerScreen, label: L("Tela", "Screen")
                    )
                }
                NToggle(L("Fechar ao clicar fora", "Close when clicking outside"), isOn: $settings.settings.general.closesOnOutsideClick)
                    .settingsLine()
            }
            shortcuts
        }
    }

    private var languages: [NOption<AppLanguage?>] {
        [
            NOption(nil, L("Do sistema", "System")), NOption(.portuguese, "Português"), NOption(.english, "English"),
        ]
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NToggle(L("Abrir ao iniciar sessão", "Open at login"), isOn: $model.launchesAtLogin)
            if let problem = model.loginProblem { ProblemText(problem) }
        }
        .settingsLine()
        .nAnimation(.control, value: model.loginProblem)
        .onAppear { model.readLaunchAtLogin() }
    }

    private var shortcuts: some View {
        SettingsGroup(
            L("Atalhos", "Shortcuts"),
            footer: L("Funcionam em qualquer app. Clique em um para trocar.", "They work in any app. Click one to change it.")
        ) {
            ForEach(Hotkey.allCases, id: \.self) { hotkey in
                SettingsRow(hotkey.title, detail: detail(of: hotkey), isWarning: isOnlyWayMissing(hotkey)) {
                    NShortcutRecorder(hotkey: hotkey, store: model.hotkeys)
                }
            }
        } trailing: {
            if !Hotkey.allCases.allSatisfy(model.hotkeys.isDefault) {
                NButton(L("Restaurar padrões", "Restore defaults"), kind: .ghost, size: .small) { model.hotkeys.resetAll() }
            }
        }
    }

    private func isOnlyWayMissing(_ hotkey: Hotkey) -> Bool { hotkey == .toggle && model.hotkeys[.toggle] == nil }

    private func detail(of hotkey: Hotkey) -> String? {
        if isOnlyWayMissing(hotkey) {
            return L("Sem ele, só dá para abrir pelo Finder ou pelo Spotlight.", "Without it, only Finder or Spotlight opens it.")
        }
        return hotkey == .panic ? L("Some na hora, com tudo o que estiver aberto", "Gone at once, with everything that is open") : nil
    }
}
