import NocthlyCore
import NocthlyDesign
import SwiftUI

struct AISection: View {
    @Bindable var model: SettingsModel

    private var providers: ProvidersModel { model.providers }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage {
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                SettingsLines {
                    ForEach(providers.families) { ProviderRow(family: $0, model: model).setting($0.setting) }
                }
                if usesClaudeAgent { CaptionText(BackendID.claudeBillingNote).transition(.opacity) }
            }
            .nAnimation(.control, value: usesClaudeAgent)
            SettingsGroup(L("Quem responde", "Who answers")) {
                WhoAnswers(purpose: .assistant, model: model).setting(.assistantModel)
                WhoAnswers(purpose: .meetingAnswer, model: model).setting(.meetingModel)
                SettingsFoldRow(title: SettingID.otherModels.title, isOpen: $model.unfolded[isOpen: .answers]) {
                    WhoAnswers(purpose: .summary, model: model)
                    WhoAnswers(purpose: .quick, model: model)
                }
                .setting(.otherModels)
                instructions($settings.settings.ai.instructions)
            }
        }
        .task { await providers.load() }
        .task(id: providers.signingIn) { await providers.followSignIn() }
        .modifier(KeyRemoval(providers: providers))
    }

    /// Whoever answers through the subscription has to know what it means.
    private var usesClaudeAgent: Bool {
        switch providers.states[.claudeCLI] {
        case .ready, .needsLogin: true
        default: false
        }
    }

    private func instructions(_ text: Binding<String>) -> some View {
        let written = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return SettingsFoldRow(
            title: SettingID.instructions.title, value: written.isEmpty ? nil : String(written.prefix(40)),
            isOpen: $model.unfolded[isOpen: .instructions]
        ) {
            DraftArea(L("Seja breve e me chame de Bia", "Be brief and call me Bea"), text: text, lines: 2...6)
                .padding(.vertical, NTheme.Space.s)
        }
        .setting(.instructions)
    }
}

/// The model for one kind of work, and how much it thinks.
private struct WhoAnswers: View {
    let purpose: ModelPurpose
    @Bindable var model: SettingsModel

    private var providers: ProvidersModel { model.providers }
    private var ai: AppSettings.AI { model.settings.settings.ai }
    private var isOpen: Bool { model.choosing == purpose }
    private var own: ModelRef? { ai.models[purpose] }

    /// Meetings and summaries follow the assistant until they have a model of their own. Small tasks have another rule.
    private var used: ModelRef? { purpose == .quick ? own : model.settings.settings.model(for: purpose) }

    var body: some View {
        SettingsRow(ModelChoices.title(of: purpose), detail: problem, isWarning: true) {
            NModelChip(model: used.map(info), effort: used.flatMap { ai.efforts[$0] }, isOpen: isOpen) { model.choosing = isOpen ? nil : purpose }
                .opacity(own == nil && used != nil && !isOpen ? 0.6 : 1)
                .padding(.trailing, -10)
                .nPopover(isPresented: $model.choosing[is: purpose], alignment: .trailing, coversAnchor: true) { picker }
        }
    }

    private var picker: some View {
        NModelPicker(
            // One still being checked is not said to be disconnected: asking for its models waits for the answer.
            providers: providers.ids.map {
                NModelProvider(id: $0, name: $0.displayName, isReady: providers.states[$0] == nil || providers.isReady($0))
            },
            selection: $model.choices[purpose], effort: $model.choices[effortOf: purpose],
            models: { await models(of: $0) },
            onConnect: { connect($0) }
        )
    }

    private func info(_ ref: ModelRef) -> ModelInfo { fitting(ModelChoices.info(of: ref, in: providers.models)) }
    private func models(of id: BackendID) async -> [ModelInfo] { await providers.models(of: id).map(fitting) }

    /// Small tasks always think as little as possible, so they have no level to choose.
    private func fitting(_ info: ModelInfo) -> ModelInfo {
        guard purpose == .quick else { return info }
        var info = info
        info.efforts = []
        return info
    }

    /// The way to connect is in the lines above.
    private func connect(_ id: BackendID) {
        model.choosing = nil
        let family = AIFamily(id)
        model.seek(family.setting)
        if case .pasteKey(let key) = providers.presentation(for: family).action { model.editKey(of: key) }
    }

    /// The chosen provider was asked and is not ready.
    private var problem: String? {
        guard let id = used?.backend, providers.states[id] != nil, !providers.isReady(id) else { return nil }
        // Nothing to connect there: macOS has it or does not.
        if id == .appleOnDevice { return L("O modelo deste Mac não está pronto", "The model on this Mac is not ready") }
        return L("Falta conectar \(id.nameInText)", "\(id.displayName) is not ready")
    }
}

private extension Optional where Wrapped == ModelPurpose {
    /// Whether this is the one, for a binding that opens it and closes it.
    subscript(is purpose: ModelPurpose) -> Bool {
        get { self == purpose }
        set { if newValue { self = purpose } else if self == purpose { self = nil } }
    }
}
