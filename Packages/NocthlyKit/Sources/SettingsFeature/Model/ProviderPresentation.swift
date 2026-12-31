import Foundation
import NocthlyCore

/// How a provider's state is explained, and the one thing to do about it.
nonisolated struct ProviderPresentation: Equatable, Sendable {
    enum Tone: Sendable { case working, ready, attention, off }

    enum Action: Equatable, Sendable {
        case addKey
        /// Replace or remove.
        case manageKey
        case copyCommand(String)
        case install(URL)
        case checkAgain
    }

    var tone: Tone
    var status: String
    /// What to do or know next. `nil` when the status says it all.
    var detail: String?
    var action: Action?

    /// - Parameters:
    ///   - availability: `nil` while it is being checked.
    ///   - refusal: why the provider refused the saved key, when it did.
    init(_ id: BackendID, availability: BackendAvailability?, refusal: String? = nil) {
        guard let availability else {
            self.init(tone: .working, status: L("Verificando…", "Checking…"))
            return
        }
        switch availability {
        case .ready(let account):
            self = Self.ready(id, account: account, refusal: refusal)
        case .needsKey:
            self.init(tone: .off, status: L("Sem chave", "No key"), action: .addKey)
        case .needsLogin(let command):
            self.init(
                tone: .attention, status: L("Falta entrar na conta", "Not signed in"),
                detail: L("Execute este comando no Terminal:", "Run this command in Terminal:"), action: .copyCommand(command)
            )
        case .notInstalled(let hint):
            let page = URL(string: hint).flatMap { $0.scheme == "https" ? $0 : nil }
            self.init(
                tone: .off, status: L("Não instalado", "Not installed"),
                detail: page == nil && !hint.isEmpty ? hint : nil, action: page.map(Action.install) ?? .checkAgain
            )
        case .unavailable(let reason):
            self.init(tone: .attention, status: L("Indisponível", "Unavailable"), detail: reason, action: .checkAgain)
        }
    }

    private init(tone: Tone, status: String, detail: String? = nil, action: Action? = nil) {
        self.tone = tone
        self.status = status
        self.detail = detail
        self.action = action
    }

    private static func ready(_ id: BackendID, account: String?, refusal: String?) -> ProviderPresentation {
        if id.usesKey {
            if let refusal {
                return .init(tone: .attention, status: L("Chave recusada", "Key refused"), detail: refusal, action: .manageKey)
            }
            return .init(tone: .ready, status: L("Chave configurada", "Key configured"), action: .manageKey)
        }
        if id == .appleOnDevice { return .init(tone: .ready, status: L("Pronto, roda neste Mac", "Ready, runs on this Mac")) }
        let name = account.flatMap { $0.isEmpty ? nil : $0 }
        return .init(tone: .ready, status: name.map { L("Pronto, conta \($0)", "Ready, \($0) account") } ?? L("Pronto", "Ready"))
    }
}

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
