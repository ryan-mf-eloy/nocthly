import Foundation
import NocthlyCore
import Observation

/// The AI the person already has: found on this Mac, or reached with a key pasted here.
@Observable
final class OnboardingAI {
    /// A maker of models, by the name people know. A subscription and a key are two ways to the same one.
    nonisolated enum Maker: String, CaseIterable, Identifiable, Sendable {
        case claude, chatGPT, gemini, mac

        var id: String { rawValue }

        /// The one that costs nothing more comes first.
        var ways: [BackendID] {
            switch self {
            case .claude: [.claudeCLI, .anthropicAPI]
            case .chatGPT: [.codexCLI, .openAIAPI]
            case .gemini: [.antigravityCLI, .geminiAPI]
            case .mac: [.appleOnDevice]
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

        var name: String {
            switch self {
            case .claude: "Claude"
            case .chatGPT: "ChatGPT"
            case .gemini: "Gemini"
            case .mac: L("Neste Mac", "On this Mac")
            }
        }

        /// Catalog id of its mark.
        var mark: String {
            switch self {
            case .claude: "claude"
            case .chatGPT: "openai"
            case .gemini: "gemini"
            case .mac: "apple"
            }
        }
    }

    nonisolated enum State: Hashable, Sendable {
        case looking
        case ready(BackendID)
        /// - Parameter login: what to run in Terminal to use the subscription, when its program is installed.
        case needsKey(login: String?)
        case unavailable(String)

        var isReady: Bool { if case .ready = self { true } else { false } }
    }

    private nonisolated enum Answer: Hashable, Sendable {
        case state(BackendAvailability)
        case refusedKey
    }

    private var answers: [BackendID: Answer] = [:]
    /// The one the person pointed at.
    private var chosen: Maker?
    /// Whose key is being asked for, by a click on it.
    private(set) var opened: Maker?
    var key = ""
    private(set) var saving: Maker?
    private(set) var problem: String?
    /// The key could be anybody's: a click on one of the logos tells.
    private(set) var isAskingWhose = false
    /// Waiting for the person to sign in to this program, outside Nocthly.
    private(set) var signingIn: BackendID?

    @ObservationIgnored private let backends: [any AgentBackend]
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let signInPace: Duration

    init(backends: [any AgentBackend], secrets: any SecretStore, settings: SettingsStore, signInPace: Duration = .seconds(3)) {
        self.backends = backends
        self.secrets = secrets
        self.settings = settings
        self.signInPace = signInPace
        let current = settings.settings.ai.models[.assistant]?.backend
        chosen = current.flatMap { id in Maker.allCases.first { $0.ways.contains(id) } }
    }

    // MARK: - Reading

    var makers: [Maker] { Maker.allCases.filter { !ways(of: $0).isEmpty } }

    func state(of maker: Maker) -> State {
        let ways = ways(of: maker)
        if let way = ways.first(where: { isReady($0) }) { return .ready(way) }
        if ways.contains(where: { answers[$0] == nil }) { return .looking }
        if let key = maker.key, ways.contains(key) { return .needsKey(login: ways.lazy.compactMap(login).first) }
        if case .state(.unavailable(let reason)) = ways.first.flatMap({ answers[$0] }), !reason.isEmpty { return .unavailable(reason) }
        return .unavailable(L("Não funciona neste Mac.", "It does not work on this Mac."))
    }

    /// The one the button uses: what the person pointed at, or the first that is ready. `nil` while a better one may
    /// still turn up, so that the name on the button never changes by itself.
    var best: Maker? {
        if let chosen, state(of: chosen).isReady { return chosen }
        for maker in makers {
            switch state(of: maker) {
            case .ready: return maker
            case .looking: return nil
            case .needsKey, .unavailable: continue
            }
        }
        return nil
    }

    var isLooking: Bool { best == nil && makers.contains { state(of: $0) == .looking } }

    /// With nothing found, the key is what the step is about.
    var isAskingForKey: Bool { opened != nil || (best == nil && !isLooking) }

    /// For the maker being asked about.
    var login: String? {
        guard let opened, case .needsKey(let login) = state(of: opened) else { return nil }
        return login
    }

    private func ways(of maker: Maker) -> [BackendID] { maker.ways.filter { backend($0) != nil } }
    private func backend(_ id: BackendID) -> (any AgentBackend)? { backends.first { $0.id == id } }

    private func isReady(_ id: BackendID) -> Bool {
        if case .state(.ready) = answers[id] { true } else { false }
    }

    private func login(_ id: BackendID) -> String? {
        if case .state(.needsLogin(let command)) = answers[id] { command } else { nil }
    }

    // MARK: - Looking

    /// Asks everyone at the same time and shows each answer as it comes.
    func look() async {
        await withTaskGroup(of: (BackendID, Answer).self) { group in
            for backend in backends { group.addTask { (backend.id, await Self.ask(backend)) } }
            for await (id, answer) in group {
                // An interrupted check says nothing about the provider.
                guard !Task.isCancelled else { return }
                answers[id] = answer
            }
        }
    }

    /// Only the list of models tells whether a saved key works.
    private nonisolated static func ask(_ backend: any AgentBackend) async -> Answer {
        let state = await backend.availability()
        guard state.isReady, Maker.allCases.contains(where: { $0.key == backend.id }) else { return .state(state) }
        do {
            _ = try await backend.models()
        } catch AgentError.unauthorized {
            return .refusedKey
        } catch {
            // Offline, or slow: that is no reason to doubt the key.
        }
        return .state(state)
    }

    /// Runs while the step is on screen: signing in happens in another app, which does not tell.
    func watchSignIn() async {
        guard let id = signingIn, let backend = backend(id) else { return }
        // Six minutes, more than any browser takes.
        for _ in 0..<120 {
            do { try await Task.sleep(for: signInPace) } catch { return }
            let answer = await Self.ask(backend)
            guard !Task.isCancelled else { return }
            answers[id] = answer
            if isReady(id) {
                chosen = Maker.allCases.first { $0.ways.contains(id) }
                break
            }
        }
        signingIn = nil
        if isReady(id) { opened = nil }
    }

    /// The command is on the clipboard and the person goes to Terminal.
    func startSignIn() {
        guard let opened else { return }
        signingIn = ways(of: opened).first { login($0) != nil }
    }

    // MARK: - Choosing

    /// A click on a logo.
    func point(at maker: Maker) {
        if isAskingWhose, maker.key != nil {
            Task { await save(PastedKey(key).text, for: maker) }
            return
        }
        problem = nil
        switch state(of: maker) {
        case .looking: break
        case .ready:
            chosen = maker
            closeKey()
        case .needsKey:
            if opened == maker { closeKey() } else { opened = maker }
        case .unavailable(let reason):
            closeKey()
            problem = reason
        }
    }

    /// The assistant uses it from now on, with its default model.
    func use() {
        guard let best, case .ready(let id) = state(of: best), settings.settings.ai.models[.assistant]?.backend != id else { return }
        settings.settings.ai.models[.assistant] = ModelRef(backend: id, model: "")
    }

    // MARK: - Key

    func closeKey() {
        opened = nil
        key = ""
        problem = nil
        isAskingWhose = false
        signingIn = nil
    }

    /// Something was typed or pasted.
    func keyChanged(from old: String) {
        // A refusal empties the field, and its reason has to stay.
        guard saving == nil, key != old, !key.isEmpty else { return }
        problem = nil
        isAskingWhose = false
        if PastedKey.isPasted(from: old, to: key) { Task { await submit() } }
    }

    func submit() async {
        let pasted = PastedKey(key)
        guard !pasted.text.isEmpty, saving == nil else { return }
        if let mistake = pasted.mistake {
            problem = mistake
        } else if let maker = makers.first(where: { $0.key != nil && $0.key == pasted.owner }) ?? opened {
            await save(pasted.text, for: maker)
        } else {
            isAskingWhose = true
        }
    }

    private func save(_ text: String, for maker: Maker) async {
        guard let id = maker.key, let backend = backend(id), saving == nil else { return }
        saving = maker
        isAskingWhose = false
        problem = nil
        defer { saving = nil }
        let previous = await Self.stored(for: id, in: secrets)
        guard await Self.store(text, for: id, in: secrets) else {
            problem = L("Não deu para guardar nas Chaves do macOS.", "Could not keep it in the macOS Keychain.")
            return
        }
        let answer = await Self.ask(backend)
        if answer == .refusedKey {
            // A key that does not work must not stay in the way of one that does.
            _ = await Self.store(previous, for: id, in: secrets)
            // Empty again, or the next one would be pasted after it.
            key = ""
            problem = L("O \(maker.name) não aceitou esta chave.", "\(maker.name) did not accept this key.")
            return
        }
        answers[id] = answer
        chosen = maker
        closeKey()
    }

    // The Keychain can take a while to answer, so it is never called on the main thread.

    @concurrent
    private nonisolated static func stored(for id: BackendID, in secrets: any SecretStore) async -> String? {
        (try? secrets.secret(for: id.rawValue)) ?? nil
    }

    @concurrent
    private nonisolated static func store(_ key: String?, for id: BackendID, in secrets: any SecretStore) async -> Bool {
        do {
            try secrets.setSecret(key, for: id.rawValue)
            return true
        } catch {
            return false
        }
    }
}
