import NocthlyCore

/// The words of the model pickers.
nonisolated enum ModelChoices {
    static func title(of purpose: ModelPurpose) -> String {
        switch purpose {
        case .assistant: L("Assistente", "Assistant")
        case .meetingAnswer: L("Respostas em reunião", "Meeting answers")
        case .summary: L("Resumos", "Summaries")
        case .quick: L("Tarefas rápidas", "Quick tasks")
        }
    }

    static func detail(of purpose: ModelPurpose) -> String {
        switch purpose {
        case .assistant: L("Conversas e pedidos", "Conversations and requests")
        case .meetingAnswer: L("Quando chamam você", "When someone calls you")
        case .summary: L("No fim de cada reunião", "At the end of each meeting")
        case .quick: L("Títulos e textos curtos", "Titles and short texts")
        }
    }

    /// What happens without a choice.
    static func automatic(for purpose: ModelPurpose) -> String {
        switch purpose {
        case .assistant, .quick: L("Automático", "Automatic")
        case .meetingAnswer, .summary: L("Igual ao assistente", "Same as assistant")
        }
    }

    static func automaticDetail(for purpose: ModelPurpose) -> String? {
        switch purpose {
        case .assistant: L("A primeira IA pronta", "The first AI that is ready")
        case .quick: L("O modelo do Mac, se houver", "The Mac's own model, if there is one")
        case .meetingAnswer, .summary: nil
        }
    }

    /// The chosen model's name, or its id while the names are not known.
    static func name(of ref: ModelRef, in models: [BackendID: [ModelInfo]]) -> String {
        if let info = models[ref.backend]?.first(where: { $0.ref.model == ref.model }) { return info.name }
        return ref.model.isEmpty ? L("Padrão de \(ref.backend.displayName)", "\(ref.backend.displayName) default") : ref.model
    }
}
