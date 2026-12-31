import Foundation
import NocthlyCore

/// Picks the provider and the model for each purpose.
///
/// A model the person chose is always respected: when it is not ready, the request fails with the reason instead of
/// going to another provider behind their back. Without a choice, the first ready provider answers: the subscriptions the
/// person already pays for, then the keys, then the on-device model.
public struct ModelRouter: Sendable {
    public struct Choice: Sendable {
        public var backend: any AgentBackend
        public var model: ModelRef
        /// The level the person chose for this model. Nil leaves it to the service.
        public var effort: ReasoningEffort?
    }

    static let order: [BackendID] = [.claudeCLI, .codexCLI, .antigravityCLI, .anthropicAPI, .openAIAPI, .geminiAPI, .appleOnDevice]
    /// Starting a program for a title takes longer than the title, so small tasks try the keys first.
    static let quickOrder: [BackendID] = [.anthropicAPI, .openAIAPI, .geminiAPI, .claudeCLI, .codexCLI, .antigravityCLI, .appleOnDevice]

    private static let defaultModels: [BackendID: String] = [
        .anthropicAPI: AnthropicBackend.defaultModel, .openAIAPI: OpenAIBackend.defaultModel, .geminiAPI: GeminiBackend.defaultModel,
    ]

    /// Fast, cheap models for titles and other small tasks.
    private static let lightModels: [BackendID: String] = [
        .anthropicAPI: AnthropicBackend.lightModel, .openAIAPI: OpenAIBackend.lightModel, .geminiAPI: GeminiBackend.lightModel,
    ]

    private let backends: [BackendID: any AgentBackend]
    private let settings: @Sendable () -> AppSettings
    /// Asking a command-line agent whether it is signed in starts a process, so a good answer is kept for a minute.
    private let readyUntil = MutexBox<[BackendID: ContinuousClock.Instant]>([:])

    public init(backends: [any AgentBackend], settings: @escaping @Sendable () -> AppSettings) {
        self.backends = Dictionary(backends.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.settings = settings
    }

    /// - Parameters:
    ///   - override: the conversation's own model, stronger than the settings.
    ///   - needsImages: leaves out the on-device model, which only reads text, unless it was chosen.
    ///   - length: characters to read. Small tasks with more than the on-device model can take go to another one.
    public func choose(
        for purpose: ModelPurpose, override: ModelRef? = nil, needsImages: Bool = false, length: Int = 0
    ) async throws -> Choice {
        var choice = try await model(for: purpose, override: override, needsImages: needsImages, length: length)
        // Small tasks have a small limit of tokens, which a heavy level could use up before writing anything.
        if purpose != .quick { choice.effort = settings().ai.efforts[choice.model] }
        return choice
    }

    private func model(for purpose: ModelPurpose, override: ModelRef?, needsImages: Bool, length: Int) async throws -> Choice {
        let settings = settings()
        if let chosen = override ?? settings.ai.models[purpose] { return try await explicit(chosen) }
        if purpose == .quick, !needsImages, length <= OnDevicePrompt.limit, let local = await ready(.appleOnDevice) {
            return choice(local, light: true)
        }
        if let chosen = settings.model(for: purpose) { return try await explicit(chosen) }
        for id in purpose == .quick ? Self.quickOrder : Self.order where !(needsImages && id == .appleOnDevice) {
            if let backend = await ready(id) { return choice(backend, light: purpose == .quick) }
        }
        if needsImages, await ready(.appleOnDevice) != nil {
            throw AgentError.unavailable(L(
                "A IA no dispositivo não vê imagens. Tire a imagem, adicione uma chave ou entre em um agente nos Ajustes.",
                "The on-device AI cannot see images. Remove the image, add a key or sign in to an agent in Settings."
            ))
        }
        throw AgentError.unavailable(L(
            "Nenhuma IA está pronta. Adicione uma chave ou entre em um agente nos Ajustes.",
            "No AI is ready. Add a key or sign in to an agent in Settings."
        ))
    }

    /// For the title of a conversation: the model chosen for small tasks, the on-device one, or a light model of the
    /// provider that already saw the conversation. `nil` when that would need a command-line agent.
    func chooseForTitle(after answer: Choice) async -> Choice? {
        if let chosen = settings().ai.models[.quick] { return try? await explicit(chosen) }
        if let local = await ready(.appleOnDevice) { return choice(local, light: true) }
        return answer.backend.id.usesSubscription ? nil : choice(answer.backend, light: true)
    }

    private func choice(_ backend: any AgentBackend, light: Bool) -> Choice {
        let model = (light ? Self.lightModels[backend.id] : nil) ?? Self.defaultModels[backend.id] ?? ""
        return Choice(backend: backend, model: ModelRef(backend: backend.id, model: model))
    }

    private func explicit(_ ref: ModelRef) async throws -> Choice {
        guard let backend = backends[ref.backend] else {
            throw AgentError.unavailable(L("\(ref.backend.displayName) não está disponível.", "\(ref.backend.displayName) is not available."))
        }
        let state = await availability(of: backend)
        guard state.isReady else { throw Self.error(for: state, backend: ref.backend) }
        return ref.model.isEmpty ? choice(backend, light: false) : Choice(backend: backend, model: ref)
    }

    private func ready(_ id: BackendID) async -> (any AgentBackend)? {
        guard let backend = backends[id], await availability(of: backend).isReady else { return nil }
        return backend
    }

    private func availability(of backend: any AgentBackend) async -> BackendAvailability {
        guard backend.id.usesSubscription else { return await backend.availability() }
        if let until = readyUntil.withLock({ $0[backend.id] }), until > .now { return .ready(detail: nil) }
        let state = await backend.availability()
        readyUntil.withLock { $0[backend.id] = state.isReady ? .now + .seconds(60) : nil }
        return state
    }

    private static func error(for state: BackendAvailability, backend: BackendID) -> AgentError {
        let name = backend.displayName
        return switch state {
        case .needsKey: .missingKey(backend)
        case .notInstalled: .unavailable(L("\(name) não está instalado.", "\(name) is not installed."))
        case .needsLogin(let command):
            .unavailable(L("Entre no \(name) executando \"\(command)\" no Terminal.", "Sign in to \(name) by running \"\(command)\" in Terminal."))
        case .unavailable(let reason): .unavailable(reason)
        case .ready: .unavailable(name)
        }
    }
}
