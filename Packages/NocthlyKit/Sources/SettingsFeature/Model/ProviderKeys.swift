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

    /// Always visible, whatever the state: who pays for the use.
    var billingNote: String? {
        switch self {
        case .claudeCLI:
            L("O uso conta na sua assinatura. A Anthropic recomenda a chave de API para apps como este.",
              "Usage counts on your subscription. Anthropic recommends the API key for apps like this one.")
        case .codexCLI, .antigravityCLI:
            L("O uso conta na sua assinatura.", "Usage counts on your subscription.")
        case .anthropicAPI, .openAIAPI, .geminiAPI, .appleOnDevice:
            nil
        }
    }
}

/// What a key says about itself.
nonisolated enum KeyCheck {
    static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func problem(with text: String) -> String? {
        let key = clean(text)
        if key.contains(where: \.isWhitespace) {
            return L("A chave não tem espaços. Copie de novo.", "Keys have no spaces. Copy it again.")
        }
        if key.hasPrefix("sk-ant-oat") {
            return L("Este é o login da assinatura, não uma chave.", "This is the subscription's sign-in, not a key.")
        }
        return nil
    }

    /// Only by what cannot be another provider's.
    static func owner(of key: String) -> BackendID? {
        let starts: [(String, BackendID)] = [
            ("sk-ant-", .anthropicAPI), ("sk-proj-", .openAIAPI), ("sk-svcacct-", .openAIAPI), ("AIza", .geminiAPI), ("AQ.", .geminiAPI),
        ]
        return starts.first { key.hasPrefix($0.0) }?.1
    }

    /// Nobody types this much at once, so it can be saved without another key.
    static func isPasted(_ old: String, _ new: String) -> Bool {
        new.count - old.count >= 20 && problem(with: new) == nil
    }
}
