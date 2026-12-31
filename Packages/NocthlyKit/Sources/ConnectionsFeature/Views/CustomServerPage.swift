import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A server that is not in the catalogue.
struct CustomServerPage: View {
    @Bindable var model: ConnectionsModel
    @State private var showsProblems = false

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xxxl) {
            VStack(alignment: .leading, spacing: 0) {
                NScroll {
                    VStack(alignment: .leading, spacing: NTheme.Space.l) {
                        if model.custom.existing == nil { kind }
                        if model.custom.kind == .web {
                            WebServerFields(form: $model.custom, problems: problems, onSubmit: submit)
                        } else {
                            CommandFields(form: $model.custom, problems: problems, onSubmit: submit)
                        }
                        NTextField(
                            model.custom.suggestedName.isEmpty ? L("Um nome para reconhecer", "A name you will recognize") : model.custom.suggestedName,
                            text: $model.custom.name, label: L("Nome", "Name"), onSubmit: submit
                        )
                        if let failure = model.customFailure {
                            NBanner(L("Não deu para salvar", "Could not save"), message: failure, kind: .danger)
                        }
                    }
                    .padding(2)
                    .padding(.bottom, NTheme.Space.xl)
                    .nAnimation(.control, value: model.custom.kind)
                    .nAnimation(.control, value: model.custom.signIn)
                }
                footer
            }
            note.frame(width: 188).padding(.top, NTheme.Space.xxxl + NTheme.Space.l)
        }
        .padding(.top, NTheme.Space.s)
        .onChange(of: model.custom.kind) { showsProblems = false }
    }

    private var kind: some View {
        NSegmented([
            NOption(.web, L("Endereço na web", "Web address"), symbol: "globe"),
            NOption(.command, L("Comando neste Mac", "Command on this Mac"), symbol: "terminal"),
        ], selection: $model.custom.kind, label: L("Tipo de servidor", "Kind of server"))
    }

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            NButton(buttonTitle, kind: .primary, isLoading: model.isSaving, action: submit)
        }
        .padding(.top, NTheme.Space.s)
        .padding(.bottom, NTheme.Space.xl)
    }

    private var buttonTitle: String {
        if model.custom.kind == .command, model.custom.existing == nil { return L("Continuar", "Continue") }
        return model.custom.existing == nil ? L("Conectar", "Connect") : L("Salvar", "Save")
    }

    private var note: some View {
        Group {
            if model.custom.kind == .web {
                SideNote(
                    L("O endereço MCP", "The MCP address"),
                    L("O serviço informa nas instruções dele. Quase sempre termina em /mcp.",
                      "The service gives it in its instructions. It almost always ends in /mcp."), symbol: "globe"
                )
            } else {
                SideNote(
                    L("Só de quem você confia", "Only from people you trust"),
                    L("O comando roda neste Mac com as suas permissões e vê os mesmos arquivos que você. Antes de rodar, mostramos ele inteiro.",
                      "The command runs on this Mac with your permissions and sees the same files you do. Before running it, we show all of it."),
                    symbol: "terminal"
                )
            }
        }
    }

    private var problems: [CustomServerForm.Field: String] { showsProblems ? model.custom.problems : [:] }

    private func submit() {
        showsProblems = true
        model.submitCustom()
    }
}

private struct WebServerFields: View {
    @Binding var form: CustomServerForm
    let problems: [CustomServerForm.Field: String]
    let onSubmit: @MainActor () -> Void

    var body: some View {
        NTextField(
            "https://", text: $form.address, label: L("Endereço", "Address"), error: problems[.address],
            autofocus: true, onSubmit: onSubmit
        )
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Como entrar", "How to sign in")).font(NTheme.Fonts.captionStrong).foregroundStyle(NTheme.textSecondary)
            NSegmented([
                NOption(.browser, L("Pelo navegador", "In the browser")),
                NOption(.key, L("Com uma chave", "With a key")),
                NOption(.open, L("Sem login", "No sign-in")),
            ], selection: $form.signIn, label: L("Como entrar", "How to sign in"))
        }
        if form.signIn == .browser {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                HStack(alignment: .top, spacing: NTheme.Space.m) {
                    NTextField(
                        L("Opcional", "Optional"), text: $form.clientID, label: L("ID do cliente", "Client ID"), error: problems[.client],
                        onSubmit: onSubmit
                    )
                    NSecureField(
                        form.keepsClientSecret ? L("Guardado", "Saved") : L("Opcional", "Optional"), text: $form.clientSecret,
                        label: L("Segredo do cliente", "Client secret"), onSubmit: onSubmit
                    )
                }
                Text(L("Só para serviços que pedem um app OAuth seu. Cadastre nele o endereço de retorno http://127.0.0.1/callback.",
                       "Only for services that need your own OAuth app. Set its redirect address to http://127.0.0.1/callback."))
                    .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if form.signIn == .key {
            NSecureField(
                form.keepsKey ? L("Guardada. Deixe vazio para manter.", "Saved. Leave empty to keep it.") : "",
                text: $form.key, label: L("Chave", "Key"), error: problems[.key], onSubmit: onSubmit
            )
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                NTextField("Authorization", text: $form.header, label: L("Cabeçalho", "Header"), error: problems[.header], onSubmit: onSubmit)
                NTextField(L("vazio", "empty"), text: $form.prefix, label: L("Antes da chave", "Before the key"), onSubmit: onSubmit)
            }
        }
    }
}

private struct CommandFields: View {
    @Binding var form: CustomServerForm
    let problems: [CustomServerForm.Field: String]
    let onSubmit: @MainActor () -> Void

    var body: some View {
        NTextField(
            "npx -y @modelcontextprotocol/server-filesystem ~/Documents", text: $form.command,
            label: L("Comando e argumentos", "Command and arguments"), error: problems[.command], autofocus: true, onSubmit: onSubmit
        )
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Variáveis de ambiente", "Environment variables")) {
                NIconButton("plus", label: L("Adicionar variável", "Add a variable")) { form.variables.append(.init()) }
            }
            ForEach($form.variables) { $variable in
                HStack(alignment: .top, spacing: NTheme.Space.s) {
                    NTextField("API_KEY", text: $variable.name, error: problems[.variable(variable.id)], onSubmit: onSubmit)
                        .frame(width: 150)
                    NSecureField(
                        variable.saved == nil ? L("Valor", "Value") : L("Guardado", "Saved"), text: $variable.value, onSubmit: onSubmit
                    )
                    NIconButton("minus", label: L("Tirar \(variable.name)", "Remove \(variable.name)")) {
                        form.variables.removeAll { $0.id == variable.id }
                    }
                }
            }
        }
        .nAnimation(.control, value: form.variables.count)
    }
}
