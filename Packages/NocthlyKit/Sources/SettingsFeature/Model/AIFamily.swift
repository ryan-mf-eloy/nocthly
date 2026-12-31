import Foundation
import NocthlyCore

/// A maker of models, the way people know it. The subscription and the key are two ways to the same one.
nonisolated enum AIFamily: String, CaseIterable, Identifiable, Sendable {
    case claude, chatGPT, gemini, mac

    var id: String { rawValue }

    init(_ backend: BackendID) {
        self = switch backend {
        case .claudeCLI, .anthropicAPI: .claude
        case .codexCLI, .openAIAPI: .chatGPT
        case .antigravityCLI, .geminiAPI: .gemini
        case .appleOnDevice: .mac
        }
    }

    /// The official program that uses the person's subscription.
    var subscription: BackendID? {
        switch self {
        case .claude: .claudeCLI
        case .chatGPT: .codexCLI
        case .gemini: .antigravityCLI
        case .mac: nil
        }
    }

    var key: BackendID? {
        switch self {
        case .claude: .anthropicAPI
        case .chatGPT: .openAIAPI
        case .gemini: .geminiAPI
        case .mac: nil
        }
    }

    var setting: SettingID {
        switch self {
        case .claude: .claude
        case .chatGPT: .chatGPT
        case .gemini: .gemini
        case .mac: .onThisMac
        }
    }

    var name: String { setting.title }

    /// Catalog id of its mark.
    var mark: String {
        switch self {
        case .claude: "claude"
        case .chatGPT: "openai"
        case .gemini: "gemini"
        case .mac: "apple"
        }
    }

    /// The name of the program, as its makers write it.
    var program: String {
        switch self {
        case .claude: "Claude Code"
        case .chatGPT: "Codex"
        case .gemini: "Antigravity"
        case .mac: ""
        }
    }
}

/// One maker in a line: how it is reached, and the one thing to do about it.
///
/// The way is chosen by itself: the subscription when its program is here and signed in, otherwise a key.
nonisolated struct FamilyPresentation: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case pasteKey(BackendID)
        case signIn(BackendID, command: String)
        case checkAgain(BackendID)
    }

    enum Tone: Sendable { case working, ready, attention, off }

    /// What is rarely needed, in the menu of the line.
    enum Extra: Equatable, Sendable {
        case pasteKey(BackendID), replaceKey(BackendID), removeKey(BackendID)
        case signIn(BackendID, command: String)
        case install(URL)
        case checkAgain(BackendID)
    }

    var tone: Tone
    /// `nil` when the action says it all.
    var status: String?
    var action: Action?
    var extras: [Extra] = []

    /// - Parameters:
    ///   - checking: the ways that have not answered yet.
    ///   - refusals: keys that their service did not accept.
    init(
        _ family: AIFamily, states: [BackendID: BackendAvailability], checking: Set<BackendID> = [], refusals: [BackendID: String] = [:]
    ) {
        guard let key = family.key, let subscription = family.subscription else {
            self = Self.mac(states[.appleOnDevice])
            return
        }
        let program = states[subscription], hasKey = states[key]?.isReady == true, isRefused = refusals[key] != nil
        let keyExtras: [Extra] = hasKey ? [.replaceKey(key), .removeKey(key)] : [.pasteKey(key)]

        if case .ready(let plan) = program {
            let name = plan.flatMap { $0.isEmpty ? nil : $0 }
            tone = .ready
            status = hasKey && !isRefused
                ? L("Assinatura e chave", "Subscription and key")
                : name.map { L("Assinatura \($0)", "\($0) subscription") } ?? L("Sua assinatura", "Your subscription")
            extras = keyExtras + [.checkAgain(subscription)]
        } else if hasKey {
            tone = isRefused ? .attention : .ready
            status = isRefused ? L("Chave recusada", "Key refused") : L("Com a sua chave", "With your key")
            action = isRefused ? .pasteKey(key) : nil
            extras = (isRefused ? [.removeKey(key)] : keyExtras) + Self.toSubscription(program, subscription)
        } else if !checking.isDisjoint(with: [key, subscription]) {
            tone = .working
            status = L("Verificando", "Checking")
        } else {
            switch program {
            case .needsLogin(let command):
                tone = .off
                status = L("Falta entrar na conta", "Not signed in yet")
                action = .signIn(subscription, command: command)
                extras = keyExtras + [.checkAgain(subscription)]
            case .unavailable(let reason):
                tone = .attention
                status = reason
                action = .checkAgain(subscription)
                extras = keyExtras
            default:
                tone = .off
                action = .pasteKey(key)
                extras = Self.toSubscription(program, subscription)
            }
        }
    }

    /// What to type in the Terminal to sign in, whether that is the next step or only one more way, in the menu.
    var signInCommand: String? {
        if case .signIn(_, let command) = action { return command }
        return extras.lazy.compactMap { if case .signIn(_, let command) = $0 { command } else { nil } }.first
    }

    private init(tone: Tone, status: String?, action: Action? = nil) {
        self.tone = tone
        self.status = status
        self.action = action
    }

    private static func mac(_ state: BackendAvailability?) -> FamilyPresentation {
        switch state {
        case nil: .init(tone: .working, status: L("Verificando", "Checking"))
        case .ready: .init(tone: .ready, status: L("Funciona sem internet", "Works offline"))
        case .unavailable(let reason): .init(tone: .attention, status: reason, action: .checkAgain(.appleOnDevice))
        default: .init(tone: .off, status: L("Indisponível", "Unavailable"), action: .checkAgain(.appleOnDevice))
        }
    }

    private static func toSubscription(_ program: BackendAvailability?, _ id: BackendID) -> [Extra] {
        switch program {
        case .needsLogin(let command): return [.signIn(id, command: command), .checkAgain(id)]
        case .notInstalled(let hint):
            // Only a page that nobody on the way can change.
            guard let page = URL(string: hint), page.scheme == "https" else { return [.checkAgain(id)] }
            return [.install(page), .checkAgain(id)]
        case .unavailable: return [.checkAgain(id)]
        default: return []
        }
    }
}
