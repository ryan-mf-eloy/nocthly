import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The last stop before something runs on this Mac: every command, whole. Return alone does not accept it.
struct CommandReviewPage: View {
    let model: ConnectionsModel
    let connections: [NewConnection]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.xl) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                        Text(L("Ele roda com as suas permissões sempre que o Nocthly abre: lê seus arquivos e usa sua internet. Continue só se confia em quem fez.",
                               "It runs with your permissions every time Nocthly opens: it reads your files and uses your internet. Go on only if you trust who made it."))
                            .font(NTheme.Fonts.body)
                            .foregroundStyle(NTheme.textSecondary)
                            .lineSpacing(2)
                            .frame(maxWidth: 520, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    ForEach(commands) { CommandCard(connection: $0) }
                    if others > 0 {
                        Text(others == 1
                            ? L("Mais 1 servidor na web será adicionado junto.", "1 more server on the web will be added too.")
                            : L("Mais \(others) servidores na web serão adicionados junto.", "\(others) more servers on the web will be added too."))
                            .font(NTheme.Fonts.caption)
                            .foregroundStyle(NTheme.textSecondary)
                    }
                }
                .padding(.top, NTheme.Space.l)
                .padding(.bottom, NTheme.Space.xl)
            }
            HStack(spacing: NTheme.Space.s) {
                Spacer(minLength: 0)
                NButton(L("Voltar", "Back")) { model.goBack() }
                NButton(L("Rodar e conectar", "Run and connect"), kind: .primary, isLoading: model.isSaving) { model.confirmCommands() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .nTooltip("⌘↩")
            }
            .padding(.top, NTheme.Space.s)
            .padding(.bottom, NTheme.Space.xl)
        }
        .takesKeys()
    }

    private var commands: [NewConnection] { connections.filter { $0.config.transport.commandLine != nil } }
    private var others: Int { connections.count - commands.count }

    private var title: String {
        commands.count == 1
            ? L("Rodar este comando neste Mac?", "Run this command on this Mac?")
            : L("Rodar estes \(commands.count) comandos neste Mac?", "Run these \(commands.count) commands on this Mac?")
    }
}

private struct CommandCard: View {
    let connection: NewConnection

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Text(revealed(connection.config.name)).font(NTheme.Fonts.captionStrong).foregroundStyle(NTheme.textSecondary)
            ExactText(connection.config.transport.commandLine ?? "").textSelection(.enabled)
            if !variables.isEmpty {
                Text(L("Com as variáveis ", "With the variables ") + variables)
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Only the names: the values are often keys.
    private var variables: String {
        guard case .stdio(_, _, let environment) = connection.config.transport else { return "" }
        return environment.keys.sorted().map(revealed).formatted(.list(type: .and).locale(AppLanguage.current.locale))
    }
}
