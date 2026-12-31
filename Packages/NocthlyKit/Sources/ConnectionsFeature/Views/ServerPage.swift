import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A server that is not in the catalogue, being changed. What few servers need is folded.
struct ServerPage: View {
    @Bindable var model: ConnectionsModel
    @State private var showsProblems = false

    var body: some View {
        NScroll {
            VStack(alignment: .leading, spacing: NTheme.Space.l) {
                if model.server.kind == .web {
                    WebFields(form: $model.server, problems: problems, onSubmit: submit)
                } else {
                    CommandFields(form: $model.server, problems: problems, onSubmit: submit)
                }
                if let failure = model.failure { Caution(failure) }
                HStack {
                    Spacer(minLength: 0)
                    NButton(L("Salvar", "Save"), kind: .primary, isLoading: model.isSaving, action: submit)
                }
            }
            .padding(.horizontal, NTheme.Space.inset)
            .padding(.top, NTheme.Space.m)
            .padding(.bottom, NTheme.Space.xl)
            .fitsPanel(model.notch)
        }
        .nAnimation(.control, value: model.server.signIn)
        .nAnimation(.control, value: model.server.variables.count)
    }

    private var problems: [CustomServerForm.Field: String] { showsProblems ? model.server.problems : [:] }

    private func submit() {
        showsProblems = true
        model.submitServer()
    }
}

private struct WebFields: View {
    @Binding var form: CustomServerForm
    let problems: [CustomServerForm.Field: String]
    let onSubmit: @MainActor () -> Void
    @State private var showsMore = false

    var body: some View {
        NTextField("https://", text: $form.address, label: L("Endereço", "Address"), error: problems[.address], onSubmit: onSubmit)
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Text(L("Login", "Sign-in")).nText(.caption, NTheme.textSecondary)
            HStack(spacing: NTheme.Space.s) {
                NSegmented([
                    NOption(.browser, L("Navegador", "Browser")), NOption(.key, L("Chave", "Key")), NOption(.open, L("Nenhum", "None")),
                ], selection: $form.signIn, label: L("Login", "Sign-in"))
                Spacer(minLength: 0)
                if form.signIn != .open, !isOpen {
                    NButton(L("Avançado", "Advanced"), kind: .ghost) { showsMore = true }
                }
            }
        }
        if form.signIn == .key {
            NSecureField(
                form.keepsKey ? L("Guardada", "Saved") : L("Cole a chave", "Paste the key"), text: $form.key,
                label: L("Chave", "Key"), error: problems[.key], onSubmit: onSubmit
            )
        }
        if isOpen { more.transition(.opacity.combined(with: .offset(y: -6))) }
    }

    /// Open by itself when there is something in it, or the server asked for it.
    private var isOpen: Bool {
        switch form.signIn {
        case .open: false
        case .key: showsMore || form.header != "Authorization" || form.prefix != "Bearer "
        case .browser: showsMore || !form.clientID.isEmpty || form.needsClient
        }
    }

    private var more: some View {
        HStack(alignment: .top, spacing: NTheme.Space.l) {
            if form.signIn == .key {
                NTextField("Authorization", text: $form.header, label: L("Cabeçalho", "Header"), error: problems[.header], onSubmit: onSubmit)
                NTextField(L("Nada", "Nothing"), text: $form.prefix, label: L("Antes da chave", "Before the key"), onSubmit: onSubmit)
            } else {
                NTextField(L("Do seu app OAuth", "From your OAuth app"), text: $form.clientID, label: "Client ID", error: problems[.client], onSubmit: onSubmit)
                NSecureField(
                    form.keepsClientSecret ? L("Guardado", "Saved") : L("Opcional", "Optional"), text: $form.clientSecret,
                    label: "Client Secret", onSubmit: onSubmit
                )
            }
        }
    }
}

private struct CommandFields: View {
    @Binding var form: CustomServerForm
    let problems: [CustomServerForm.Field: String]
    let onSubmit: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Comando", "Command")).nText(.caption, NTheme.textSecondary)
            NTextArea("npx -y", text: $form.command, lines: 1...4, style: .code, isBordered: false, onSubmit: onSubmit)
            NDivider()
            if let problem = problems[.command] { Text(problem).nText(.caption, NTheme.danger) }
        }
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Variáveis", "Variables")) {
                NIconButton("plus", label: L("Adicionar variável", "Add a variable")) { form.variables.append(.init()) }
                    .padding(.trailing, -8)
            }
            ForEach($form.variables) { $variable in
                HStack(alignment: .top, spacing: NTheme.Space.m) {
                    NTextField("API_KEY", text: $variable.name, error: problems[.variable(variable.id)], onSubmit: onSubmit).frame(width: 180)
                    NSecureField(variable.saved == nil ? L("Valor", "Value") : L("Guardado", "Saved"), text: $variable.value, onSubmit: onSubmit)
                    NIconButton("minus", label: L("Tirar \(variable.name)", "Remove \(variable.name)")) {
                        form.variables.removeAll { $0.id == variable.id }
                    }
                    .padding(.trailing, -8)
                }
                .transition(.opacity)
            }
        }
    }
}
