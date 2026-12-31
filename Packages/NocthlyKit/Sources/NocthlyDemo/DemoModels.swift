import NocthlyCore

/// The models of each provider as they are at the end of 2026, with five, four, three or no levels of reasoning.
public enum DemoModels {
    /// The one the demo conversations use.
    public static let standard = ModelRef(backend: .anthropicAPI, model: "claude-opus-5-6")

    public static func of(_ backend: BackendID) -> [ModelInfo] {
        func model(
            _ id: String, _ name: String, _ detail: String?, _ efforts: [ReasoningEffort] = [], _ standard: ReasoningEffort? = nil,
            isPrevious: Bool = false
        ) -> ModelInfo {
            ModelInfo(
                ref: ModelRef(backend: backend, model: id), name: name, detail: detail, efforts: efforts, defaultEffort: standard,
                isPrevious: isPrevious
            )
        }
        func account(_ name: String, _ efforts: [ReasoningEffort], _ standard: ReasoningEffort) -> ModelInfo {
            model("", L("Padrão da sua conta", "Your account's default"), name, efforts, standard)
        }
        let toHigh: [ReasoningEffort] = [.low, .medium, .high], toExtraHigh = toHigh + [.xhigh], toMax = toExtraHigh + [.max]
        let mostCapable = L("o mais capaz", "most capable"), complex = L("para trabalho complexo", "for complex work")
        let balanced = L("equilíbrio", "balanced"), fastest = L("o mais rápido", "fastest"), everyday = L("para o dia a dia", "for everyday work")
        let cheapest = L("o mais econômico", "most affordable"), affordable = L("rápido e econômico", "fast and affordable")

        return switch backend {
        case .anthropicAPI: [
            model("claude-opus-5-6", "Claude Opus 5.6", complex, toMax, .medium),
            model("claude-sonnet-5-6", "Claude Sonnet 5.6", balanced, toMax, .medium),
            model("claude-haiku-5-5", "Claude Haiku 5.5", fastest, toMax, .medium),
            model("claude-opus-5-5", "Claude Opus 5.5", nil, toMax, .medium, isPrevious: true),
            model("claude-opus-4-6", "Claude Opus 4.6", nil, toHigh + [.max], .high, isPrevious: true),
            model("claude-haiku-4-5", "Claude Haiku 4.5", nil, isPrevious: true),
        ]
        case .claudeCLI: [
            account("Claude Opus 5.6", toMax, .medium),
            model("opus", "Claude Opus 5.6", complex, toMax, .medium),
            model("sonnet", "Claude Sonnet 5.6", balanced, toMax, .medium),
            model("haiku", "Claude Haiku 5.5", fastest, toMax, .medium),
        ]
        case .openAIAPI: [
            model("gpt-6.3-astra", "GPT-6.3 Astra", mostCapable, toMax, .medium),
            model("gpt-6.2-sol", "GPT-6.2 Sol", everyday, toMax, .medium),
            model("gpt-6-luna", "GPT-6 Luna", cheapest, [.off] + toMax, .medium),
            model("gpt-5.5", "GPT-5.5", nil, [.off] + toExtraHigh, .medium, isPrevious: true),
        ]
        case .codexCLI: [
            account("GPT-6.3 Astra", toMax, .low),
            model("gpt-6.3-astra", "GPT-6.3 Astra", mostCapable, toMax, .low),
            model("gpt-6.2-sol", "GPT-6.2 Sol", everyday, toMax, .low),
            model("gpt-6-luna", "GPT-6 Luna", cheapest, toMax, .medium),
        ]
        case .geminiAPI: [
            model("gemini-4-carbon", "Gemini Carbon", mostCapable, toHigh, .medium),
            model("gemini-4-neon", "Gemini Neon", balanced, toExtraHigh, .high),
            model("gemini-helium", "Gemini Helium", affordable, [.minimal] + toExtraHigh, .high),
            model("gemini-3.8-flash", "Gemini 3.8 Flash", nil, toHigh, .medium, isPrevious: true),
        ]
        case .antigravityCLI: [
            account("Gemini Helium", toExtraHigh, .high),
            model("gemini-4-carbon", "Gemini Carbon", mostCapable, toHigh, .medium),
            model("gemini-4-neon", "Gemini Neon", balanced, toExtraHigh, .high),
            model("gemini-helium", "Gemini Helium", affordable, toExtraHigh, .high),
        ]
        case .appleOnDevice: [
            ModelInfo(
                ref: ModelRef(backend: backend, model: ""), name: L("Modelo da Apple", "Apple model"),
                detail: L("roda neste Mac", "runs on this Mac"), supportsImages: false
            ),
        ]
        }
    }
}
