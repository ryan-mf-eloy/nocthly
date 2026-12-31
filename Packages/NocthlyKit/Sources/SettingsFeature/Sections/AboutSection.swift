import NocthlyCore
import NocthlyDesign
import SwiftUI

struct AboutSection: View {
    let model: SettingsModel

    var body: some View {
        SettingsPage {
            identity
            updates
            SettingsGroup {
                SettingsRow(L("Código aberto", "Open source"), detail: L("Licença MIT", "MIT licence")) {
                    HStack(spacing: NTheme.Space.l) {
                        link(L("Licença", "Licence"), Project.license)
                        link("GitHub", Project.repository)
                    }
                }
                SettingsRow(L("Apresentação", "Introduction"), detail: L("Os primeiros passos, de novo", "The first steps, once more")) {
                    NButton(L("Rever", "See again"), size: .small) { model.notch.send(.open(.onboarding)) }
                }
            }
            licences
        }
    }

    private var identity: some View {
        HStack(spacing: NTheme.Space.l) {
            NocthlyFace().frame(width: 58, height: 55)
            VStack(alignment: .leading, spacing: 3) {
                Text("Nocthly").font(NTheme.Fonts.display).accessibilityAddTraits(.isHeader)
                Text(model.updates.version).font(NTheme.Fonts.number()).foregroundStyle(NTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NTheme.Space.s)
        .padding(.top, NTheme.Space.xs)
    }

    private var updates: some View {
        let state = model.updates.state
        return SettingsGroup {
            SettingsRow(L("Atualização", "Updates"), detail: model.updates.message, isWarning: isFailure(state)) {
                if case .available(let update) = state {
                    NButton(L("Abrir página", "Open page"), kind: .primary, size: .small) { model.services.system.open(update.pageURL) }
                } else {
                    NButton(L("Procurar atualização", "Check for update"), size: .small, isLoading: state == .checking) {
                        Task { await model.updates.check() }
                    }
                }
            }
        }
        .nAnimation(.control, value: state)
    }

    private func isFailure(_ state: UpdatesModel.State) -> Bool {
        if case .failed = state { true } else { false }
    }

    private var licences: some View {
        SettingsGroup(L("Feito com", "Built with")) {
            ForEach(ThirdParty.all) { item in
                SettingsRow(item.name) {
                    HStack(spacing: NTheme.Space.m) {
                        Text(item.license).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                        if let url = item.url {
                            NIconButton("arrow.up.right", label: L("Abrir \(item.name)", "Open \(item.name)")) { model.services.system.open(url) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func link(_ title: String, _ url: URL?) -> some View {
        if let url { LinkButton(title) { model.services.system.open(url) } }
    }
}
