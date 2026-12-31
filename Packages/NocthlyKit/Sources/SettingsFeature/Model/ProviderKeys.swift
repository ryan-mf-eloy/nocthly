import Foundation
import NocthlyCore

nonisolated extension BackendID {
    var usesKey: Bool {
        switch self {
        case .anthropicAPI, .openAIAPI, .geminiAPI: true
        case .claudeCLI, .codexCLI, .antigravityCLI, .appleOnDevice: false
        }
    }

    /// Where the person creates a key.
    var keyPage: URL? {
        switch self {
        case .anthropicAPI: URL(string: "https://platform.claude.com/settings/keys")
        case .openAIAPI: URL(string: "https://platform.openai.com/api-keys")
        case .geminiAPI: URL(string: "https://aistudio.google.com/apikey")
        case .claudeCLI, .codexCLI, .antigravityCLI, .appleOnDevice: nil
        }
    }

    /// Who pays for the use, and what the company says about it. Only Anthropic says something.
    static var claudeBillingNote: String {
        L("O uso do Claude conta na sua assinatura. A Anthropic recomenda a chave de API para apps assim.",
          "Claude usage counts on your subscription. Anthropic recommends an API key for apps like this.")
    }
}
