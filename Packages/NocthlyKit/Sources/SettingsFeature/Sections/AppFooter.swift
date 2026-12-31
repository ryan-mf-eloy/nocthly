import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The app itself, in one quiet line: version, licences, project and whether there is a newer one.
struct AppFooter: View {
    let model: SettingsModel

    var body: some View {
        let state = model.updates.state
        VStack(alignment: .leading, spacing: 0) {
            NDivider()
            HStack(spacing: NTheme.Space.m) {
                Text(model.updates.version).nText(.caption, NTheme.textTertiary)
                LinkButton(SettingID.licences.title, isExternal: false) { model.show(.licences) }.setting(.licences)
                if let page = AppLinks.repository { LinkButton("GitHub") { model.services.system.open(page) } }
                LinkButton(L("Apresentação", "Introduction"), isExternal: false) { model.notch.send(.open(.onboarding)) }.setting(.introduction)
                Spacer(minLength: 0)
                update(state).setting(.updates)
            }
            .padding(.top, NTheme.Space.xs)
            if case .failed(let reason) = state { ProblemText(reason) }
        }
        .nAnimation(.control, value: state)
    }

    @ViewBuilder
    private func update(_ state: UpdatesModel.State) -> some View {
        switch state {
        case .idle, .failed:
            LinkButton(SettingID.updates.title, isExternal: false) { Task { await model.updates.check() } }
                .accessibilityHint(L("Pergunta ao GitHub", "Asks GitHub"))
        case .checking:
            Text(L("Procurando", "Looking")).nText(.caption, NTheme.textSecondary).nShimmer()
        case .upToDate:
            HStack(spacing: 5) {
                NCheckmark(size: 11)
                Text(L("Já é a mais nova", "Up to date")).nText(.caption, NTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
        case .available(let update):
            NButton(L("Baixar a \(update.version)", "Get \(update.version)"), symbol: "arrow.up.right", size: .small) {
                model.services.system.open(update.pageURL)
            }
        }
    }
}
