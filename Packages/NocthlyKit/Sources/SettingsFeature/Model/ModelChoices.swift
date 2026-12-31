import NocthlyCore

/// Who answers what.
nonisolated enum ModelChoices {
    static func title(of purpose: ModelPurpose) -> String {
        switch purpose {
        case .assistant: SettingID.assistantModel.title
        case .meetingAnswer: SettingID.meetingModel.title
        case .summary: L("Resumos", "Summaries")
        case .quick: L("Títulos e textos curtos", "Titles and short texts")
        }
    }

    /// Works while the service has not told its models yet, e.g. offline.
    static func info(of ref: ModelRef, in models: [BackendID: [ModelInfo]]) -> ModelInfo {
        models[ref.backend]?.first { $0.ref == ref } ?? ModelInfo(ref: ref, name: name(of: ref, in: models))
    }

    /// The chosen model's name, or its id while the names are not known.
    static func name(of ref: ModelRef, in models: [BackendID: [ModelInfo]]) -> String {
        if let info = models[ref.backend]?.first(where: { $0.ref.model == ref.model }) { return info.name }
        return ref.model.isEmpty ? L("Padrão de \(ref.backend.displayName)", "\(ref.backend.displayName) default") : ref.model
    }

    /// The summary of a meeting follows its answers until it gets a model of its own.
    static func choose(_ ref: ModelRef?, for purpose: ModelPurpose, in models: inout [ModelPurpose: ModelRef]) {
        if purpose == .meetingAnswer, models[.summary] == models[.meetingAnswer] { models[.summary] = ref }
        models[purpose] = ref
    }
}

extension SettingsModel {
    /// The models and levels chosen for each kind of work, for the pickers.
    var choices: Choices {
        get { Choices(ai: settings.settings.ai) }
        set { settings.settings.ai = newValue.ai }
    }

    struct Choices {
        fileprivate var ai: AppSettings.AI

        subscript(purpose: ModelPurpose) -> ModelRef? {
            get { ai.models[purpose] }
            set { ModelChoices.choose(newValue, for: purpose, in: &ai.models) }
        }

        /// The level belongs to the model, wherever it is used.
        subscript(effortOf purpose: ModelPurpose) -> ReasoningEffort? {
            get { ai.models[purpose].flatMap { ai.efforts[$0] } }
            set { if let model = ai.models[purpose] { ai.efforts[model] = newValue } }
        }
    }
}
