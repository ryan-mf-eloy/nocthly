import NocthlyCore
import NocthlyDesign
import SwiftUI

/// A maker of models in a line: its mark, how it is reached and one thing to do. A key is pasted right in it.
struct ProviderRow: View {
    let family: AIFamily
    let model: SettingsModel
    @State private var isHovered = false

    private var providers: ProvidersModel { model.providers }
    private var isEditing: Bool { providers.editing != nil && providers.editing == family.key }
    private var isSigningIn: Bool {
        guard let program = family.subscription else { return false }
        return providers.signingIn == program && !providers.isReady(program)
    }

    var body: some View {
        let state = providers.presentation(for: family)
        HStack(spacing: NTheme.Space.m) {
            ServiceIcon(id: family.mark, name: family.name, size: 22)
                .frame(width: 24)
                .opacity(state.tone == .off && !isEditing ? 0.6 : 1)
                .accessibilityHidden(true)
            if isEditing {
                KeyEntry(family: family, model: model).transition(.opacity)
            } else {
                texts(state).transition(.opacity)
                Spacer(minLength: NTheme.Space.s)
                trailing(state).transition(.opacity)
            }
        }
        .padding(.vertical, NTheme.Space.xs)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .nAnimation(.control, value: isEditing)
        .nAnimation(.control, value: isSigningIn)
        .nAnimation(.control, value: state)
    }

    // MARK: Words

    private func texts(_ state: FamilyPresentation) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(family.name).nText(.label, NTheme.textPrimary).lineLimit(1)
            if let status = status(state) {
                Text(status)
                    .nText(.caption, state.tone == .attention && !isSigningIn ? NTheme.warning : NTheme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .nShimmer(state.tone == .working)
            }
            if providers.stuckKey == family.key, family.key != nil {
                ProblemText(L("As Chaves do macOS não soltaram a chave.", "The macOS Keychain did not let go of the key."))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func status(_ state: FamilyPresentation) -> AttributedString? {
        guard isSigningIn, let command = state.signInCommand else { return state.status.map { AttributedString($0) } }
        var code = AttributedString(command)
        code.font = NTheme.Fonts.code
        code.foregroundColor = NTheme.textPrimary
        return AttributedString(L("Cole no Terminal: ", "Paste in Terminal: ")) + code
    }

    // MARK: The state, or what to do

    private func trailing(_ state: FamilyPresentation) -> some View {
        HStack(spacing: NTheme.Space.xs) {
            if isSigningIn {
                NSpinner(size: 12, color: NTheme.textSecondary).padding(.horizontal, NTheme.Space.s)
                    .accessibilityLabel(L("Esperando você entrar", "Waiting for you to sign in"))
                NIconButton("xmark", label: L("Parar de esperar", "Stop waiting")) { providers.stopWaiting() }
            } else {
                if !state.extras.isEmpty {
                    // Rarely needed, so it is only a hint until the pointer comes.
                    NMenu(icon: "ellipsis", label: L("Opções de \(family.name)", "\(family.name) options"), items: state.extras.map(item))
                        .opacity(isHovered ? 1 : 0.5)
                }
                action(state)
            }
        }
        .layoutPriority(1)
    }

    @ViewBuilder
    private func action(_ state: FamilyPresentation) -> some View {
        switch state.action {
        case .pasteKey(let id):
            NButton(L("Colar chave", "Paste key"), symbol: "key", size: .small) { model.editKey(of: id) }
        case .signIn(let id, let command):
            NButton(L("Entrar", "Sign in"), size: .small) { model.signIn(to: id, with: command) }
                .accessibilityHint(L("Copia o comando e abre o Terminal", "Copies the command and opens Terminal"))
        case .checkAgain(let id):
            NButton(L("Tentar de novo", "Try again"), size: .small) { Task { await providers.checkAgain(id) } }
        case nil:
            if state.tone == .ready { ready }
        }
    }

    /// A tick draws itself when it has just begun to work. Later a dot is enough.
    private var ready: some View {
        ZStack {
            if let connected = providers.connected, AIFamily(connected) == family {
                NCheckmark(size: 15).transition(.opacity)
            } else {
                NStatusDot(label: L("Pronto", "Ready")).transition(.opacity)
            }
        }
        .frame(width: 20)
        .padding(.trailing, -5)
    }

    private func item(_ extra: FamilyPresentation.Extra) -> NMenuItem {
        switch extra {
        case .pasteKey(let id):
            NMenuItem(L("Colar chave de API", "Paste an API key"), symbol: "key") { model.editKey(of: id) }
        case .replaceKey(let id):
            NMenuItem(L("Trocar chave", "Replace key"), symbol: "key") { model.editKey(of: id) }
        case .removeKey(let id):
            NMenuItem(L("Remover chave", "Remove key"), symbol: "trash", isDestructive: true) { providers.removing = id }
        case .signIn(let id, let command):
            NMenuItem(L("Usar a assinatura", "Use the subscription"), symbol: "person.crop.circle") { model.signIn(to: id, with: command) }
        case .install(let page):
            NMenuItem(
                L("Usar a assinatura", "Use the subscription"), symbol: "arrow.up.right",
                detail: L("Precisa do \(family.program)", "Needs \(family.program)")
            ) { model.services.system.open(page) }
        case .checkAgain(let id):
            NMenuItem(L("Verificar de novo", "Check again"), symbol: "arrow.clockwise") { Task { await providers.checkAgain(id) } }
        }
    }
}

/// The key, in the place of the name. A pasted one saves itself; nothing ever shows it again.
private struct KeyEntry: View {
    let family: AIFamily
    let model: SettingsModel

    var body: some View {
        @Bindable var providers = model.providers
        HStack(alignment: .top, spacing: NTheme.Space.xs) {
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                NSecureField(
                    L("Cole a chave aqui", "Paste the key here"), text: $providers.draft, error: providers.draftProblem,
                    autofocus: true, onSubmit: save
                )
                .onKeyPress(.escape) {
                    model.stopEditingKey()
                    return .handled
                }
                if providers.draftProblem == nil {
                    CaptionText(L("Fica só nas Chaves do macOS", "Stays in the macOS Keychain"))
                }
            }
            .padding(.trailing, NTheme.Space.s)
            Group {
                if providers.isSaving {
                    NSpinner(size: 12, color: NTheme.textSecondary).frame(width: NTheme.minimumTarget, height: NTheme.minimumTarget)
                        .accessibilityLabel(L("Testando a chave", "Testing the key"))
                } else {
                    if let page = family.key?.keyPage {
                        NButton(L("Criar chave", "Create key"), symbol: "arrow.up.right", kind: .ghost, size: .small) {
                            model.services.system.open(page)
                        }
                    }
                    NIconButton("xmark", label: L("Cancelar", "Cancel")) { model.stopEditingKey() }
                }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, NTheme.Space.xs)
        .onChange(of: providers.draft) { old, new in
            if PastedKey.isPasted(from: old, to: new) { save() }
        }
        // Nobody comes back to a key half typed.
        .onDisappear {
            if providers.editing == family.key, !providers.isSaving { providers.edit(nil) }
        }
    }

    private func save() { Task { await model.saveKey() } }
}

/// Asks before a key is deleted: the person may not have it anywhere else.
struct KeyRemoval: ViewModifier {
    @Bindable var providers: ProvidersModel

    func body(content: Content) -> some View {
        let id = providers.removing
        content.nConfirm(
            isPresented: $providers.isAskingToRemove,
            title: L("Remover a chave de \(id?.displayName ?? "")?", "Remove the \(id?.displayName ?? "") key?"),
            message: L("Ela sai das Chaves do macOS. Para usar de novo, você vai precisar colar a chave.",
                       "It leaves the macOS Keychain. To use it again, you will need to paste the key."),
            confirmTitle: L("Remover", "Remove"), isDestructive: true
        ) {
            guard let id else { return }
            Task { await providers.removeKey(of: id) }
        }
    }
}
