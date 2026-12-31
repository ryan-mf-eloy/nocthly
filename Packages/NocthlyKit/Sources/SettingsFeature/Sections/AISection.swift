import NocthlyCore
import NocthlyDesign
import SwiftUI

struct AISection: View {
    @Bindable var model: SettingsModel

    private var providers: ProvidersModel { model.providers }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            group(L("Chaves de API", "API keys"), footer: L(
                "A chave fica nas Chaves do macOS e só é enviada ao próprio serviço.",
                "The key stays in the macOS Keychain and is only sent to its own service."
            )) { $0.usesKey }
            group(L("Assinaturas", "Subscriptions"), footer: L(
                "O Nocthly usa o programa oficial instalado no Mac e nunca lê a sua senha nem o seu login.",
                "Nocthly uses the official program installed on your Mac and never reads your password or sign-in."
            )) { $0.usesSubscription }
            group(L("Neste Mac", "On this Mac"), footer: nil) { !$0.usesKey && !$0.usesSubscription }
            ModelsGroup(providers: providers, settings: model.settings)
            instructions($settings.settings.ai.instructions)
        }
        .task { await providers.load() }
        .modifier(KeyRemoval(providers: providers))
    }

    @ViewBuilder
    private func group(_ title: String, footer: String?, where isIncluded: (BackendID) -> Bool) -> some View {
        let ids = providers.ids.filter(isIncluded)
        if !ids.isEmpty {
            SettingsGroup(title, footer: footer) {
                ForEach(ids, id: \.self) { id in
                    ProviderCard(id: id, providers: providers, system: model.services.system)
                }
            }
        }
    }

    private func instructions(_ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            NSectionHeader(L("Instruções para a IA", "Instructions for the AI")).padding(.horizontal, NTheme.Space.xs)
            DraftArea(L("Ex.: seja breve e me chame de Bia", "E.g. be brief and call me Bea"), text: text, lines: 3...7)
            Text(L("Vão junto em todos os pedidos.", "They go with every request."))
                .font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).padding(.horizontal, NTheme.Space.xs)
        }
    }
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

/// Which model does what.
private struct ModelsGroup: View {
    let providers: ProvidersModel
    @Bindable var settings: SettingsStore

    var body: some View {
        SettingsGroup(L("Qual modelo usar", "Which model to use")) {
            ForEach(ModelPurpose.allCases, id: \.self) { purpose in
                SettingsRow(ModelChoices.title(of: purpose), detail: detail(of: purpose), isWarning: isUnready(purpose)) {
                    ModelPicker(purpose: purpose, providers: providers, selection: $settings.settings.ai.models[purpose])
                }
            }
        }
    }

    /// The chosen provider was asked and is not ready.
    private func isUnready(_ purpose: ModelPurpose) -> Bool {
        guard let id = settings.settings.ai.models[purpose]?.backend, providers.states[id] != nil else { return false }
        return !providers.isReady(id)
    }

    private func detail(of purpose: ModelPurpose) -> String {
        guard isUnready(purpose), let id = settings.settings.ai.models[purpose]?.backend else { return ModelChoices.detail(of: purpose) }
        return L("\(id.displayName) não está pronto", "\(id.displayName) is not ready")
    }
}

/// The models of the providers that are ready, grouped by provider.
private struct ModelPicker: View {
    let purpose: ModelPurpose
    let providers: ProvidersModel
    @Binding var selection: ModelRef?

    var body: some View {
        NMenu(items, label: ModelChoices.title(of: purpose), width: 264, alignment: .trailing) { isOpen in
            HStack(spacing: NTheme.Space.s) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(NTheme.textSecondary)
            }
            .font(NTheme.Fonts.body)
            .padding(.horizontal, NTheme.Space.m)
            .frame(minHeight: 32)
            .background(isOpen ? NTheme.surfaceActive : NTheme.surface, in: shape)
            .overlay { shape.strokeBorder(NTheme.line) }
        }
        .frame(maxWidth: 230, alignment: .trailing)
        .accessibilityValue(title)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.control, style: .continuous) }

    private var title: String {
        selection.map { ModelChoices.name(of: $0, in: providers.models) } ?? ModelChoices.automatic(for: purpose)
    }

    private var items: [NMenuItem] {
        var items = [NMenuItem(
            ModelChoices.automatic(for: purpose), detail: ModelChoices.automaticDetail(for: purpose), isSelected: selection == nil
        ) { selection = nil }]
        for id in providers.ready {
            items.append(.header(id.displayName))
            let models = providers.models[id] ?? []
            let fallback = ModelRef(backend: id, model: "")
            if !models.contains(where: { $0.ref == fallback }) {
                items.append(item(fallback, L("Padrão do serviço", "Service default")))
            }
            items += models.map { item($0.ref, $0.name) }
        }
        return items
    }

    private func item(_ ref: ModelRef, _ title: String) -> NMenuItem {
        NMenuItem(title, isSelected: selection == ref) { selection = ref }
    }
}
