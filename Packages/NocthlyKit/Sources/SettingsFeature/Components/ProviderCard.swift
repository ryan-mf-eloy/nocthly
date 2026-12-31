import NocthlyCore
import NocthlyDesign
import SwiftUI

/// One provider: what state it is in and the one thing to do about it. Opens in place to type a key.
struct ProviderCard: View {
    let id: BackendID
    @Bindable var providers: ProvidersModel
    let system: any SystemActions
    /// Hides what is not needed in the first run.
    var isCompact = false

    private var state: ProviderPresentation { providers.presentation(for: id) }
    private var isEditing: Bool { providers.editing == id }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: NTheme.Space.m) {
                ServiceIcon(id: id.rawValue, name: id.displayName, size: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(id.displayName).font(NTheme.Fonts.label).lineLimit(1)
                    ProviderStatus(state: state)
                }
                Spacer(minLength: NTheme.Space.s)
                if !isEditing { action.layoutPriority(1) }
            }
            if !isEditing, let detail = state.detail { CaptionText(detail) }
            if providers.stuckKey == id {
                ProblemText(L("Não deu para remover a chave das Chaves do macOS.", "Could not remove the key from the macOS Keychain."))
            }
            if case .copyCommand(let command) = state.action { CommandLine(command: command, system: system) }
            if isEditing { KeyEntry(id: id, providers: providers, system: system).transition(.opacity) }
            if let note = id.billingNote, !isCompact || state.tone != .off { CaptionText(note) }
        }
        .settingsLine()
        .nAnimation(.control, value: isEditing)
        .nAnimation(.control, value: state)
        .nAnimation(.control, value: providers.stuckKey)
    }

    @ViewBuilder
    private var action: some View {
        switch state.action {
        case .addKey:
            NButton(L("Adicionar chave", "Add key"), size: .small) { providers.edit(id) }
        case .manageKey:
            NMenu(icon: "ellipsis", label: L("Opções da chave", "Key options"), items: [
                NMenuItem(L("Trocar chave", "Replace key"), symbol: "arrow.triangle.2.circlepath") { providers.edit(id) },
                NMenuItem(L("Remover chave", "Remove key"), symbol: "trash", isDestructive: true) { providers.removing = id },
            ])
        case .install(let url):
            NButton(L("Como instalar", "How to install"), size: .small) { system.open(url) }
        case .copyCommand, .checkAgain:
            NButton(L("Verificar", "Check again"), size: .small) { Task { await providers.checkAgain(id) } }
        case nil:
            EmptyView()
        }
    }
}

private struct ProviderStatus: View {
    let state: ProviderPresentation

    var body: some View {
        HStack(spacing: 5) {
            if state.tone == .working {
                NSpinner(size: 9, color: NTheme.textSecondary)
            } else {
                Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            Text(state.status).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
        }
    }

    private var color: Color {
        switch state.tone {
        case .ready: NTheme.success
        case .attention: NTheme.warning
        case .off, .working: NTheme.textTertiary
        }
    }
}

/// A command to run in Terminal, with a button that copies it.
private struct CommandLine: View {
    let command: String
    let system: any SystemActions
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: NTheme.Space.s) {
            Text(command).font(NTheme.Fonts.code).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            NIconButton(isCopied ? "checkmark" : "doc.on.doc", label: isCopied ? L("Copiado", "Copied") : L("Copiar comando", "Copy command")) {
                system.copyToClipboard(command)
                copies += 1
            }
        }
        .padding(.leading, NTheme.Space.m)
        .padding(.trailing, NTheme.Space.xs)
        .frame(minHeight: 34)
        .background(NTheme.surface, in: RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous))
        .task(id: copies) {
            guard copies > 0 else { return }
            isCopied = true
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            isCopied = false
        }
    }
}

/// The key is typed in a secure field and never shown again.
private struct KeyEntry: View {
    let id: BackendID
    @Bindable var providers: ProvidersModel
    let system: any SystemActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NSecureField(
                L("Cole a chave aqui", "Paste the key here"), text: $providers.draft, error: providers.draftProblem,
                autofocus: true, onSubmit: save
            )
            .onKeyPress(.escape) {
                providers.edit(nil)
                return .handled
            }
            HStack(spacing: NTheme.Space.s) {
                if let page = id.keyPage {
                    LinkButton(L("Onde criar a chave", "Where to create a key")) { system.open(page) }
                }
                Spacer(minLength: 0)
                NButton(L("Cancelar", "Cancel"), kind: .ghost, size: .small) { providers.edit(nil) }
                NButton(L("Salvar", "Save"), kind: .primary, size: .small, isLoading: providers.isSaving, action: save)
                    .disabled(KeyCheck.clean(providers.draft).isEmpty)
            }
        }
    }

    private func save() { Task { await providers.saveDraft() } }
}
