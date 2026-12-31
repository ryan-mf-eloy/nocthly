import Foundation
import NocthlyCore
import Observation

/// The AI providers: what is ready, the keys and the models. Shared by the settings and the first run.
@Observable
final class ProvidersModel {
    /// `nil` while unknown.
    private(set) var states: [BackendID: BackendAvailability] = [:]
    private(set) var models: [BackendID: [ModelInfo]] = [:]
    private(set) var refusals: [BackendID: String] = [:]
    private(set) var isChecking = false

    /// The provider whose key is being typed.
    private(set) var editing: BackendID?
    var draft = ""
    private(set) var draftProblem: String?
    private(set) var isSaving = false
    /// The Keychain did not let go of this provider's key.
    private(set) var stuckKey: BackendID?
    /// The provider whose key is about to be removed.
    var removing: BackendID?
    var isAskingToRemove: Bool {
        get { removing != nil }
        set { if !newValue { removing = nil } }
    }

    @ObservationIgnored let backends: [any AgentBackend]
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let settings: SettingsStore

    init(backends: [any AgentBackend], secrets: any SecretStore, settings: SettingsStore) {
        self.backends = backends
        self.secrets = secrets
        self.settings = settings
    }

    // MARK: - Reading

    /// The order the app itself tries them in.
    static let order: [BackendID] = [
        .anthropicAPI, .openAIAPI, .geminiAPI, .claudeCLI, .codexCLI, .antigravityCLI, .appleOnDevice,
    ]

    var ids: [BackendID] { Self.order.filter { id in backends.contains { $0.id == id } } }

    func presentation(for id: BackendID) -> ProviderPresentation {
        ProviderPresentation(id, availability: states[id], refusal: refusals[id])
    }

    func isReady(_ id: BackendID) -> Bool { states[id]?.isReady == true && refusals[id] == nil }

    var ready: [BackendID] { ids.filter(isReady) }

    /// The one the assistant will use: the person's choice, or the first that is ready.
    var current: BackendID? { settings.settings.ai.models[.assistant]?.backend ?? ready.first }

    // MARK: - Checking

    /// Asks every provider at the same time and shows each answer as it comes.
    func load() async {
        isChecking = true
        defer { isChecking = false }
        await withTaskGroup(of: (BackendID, BackendAvailability).self) { group in
            for backend in backends { group.addTask { (backend.id, await backend.availability()) } }
            for await (id, state) in group {
                // An interrupted check says nothing about the provider.
                guard !Task.isCancelled else { return }
                states[id] = state
            }
        }
        guard !Task.isCancelled else { return }
        await withTaskGroup(of: Void.self) { group in
            for id in ids where states[id]?.isReady == true { group.addTask { await self.loadModels(of: id) } }
        }
    }

    func checkAgain(_ id: BackendID) async {
        guard let backend = backend(id) else { return }
        states[id] = nil
        states[id] = await backend.availability()
        await loadModels(of: id)
    }

    /// Listing the models is also what tells whether a key works.
    private func loadModels(of id: BackendID) async {
        guard let backend = backend(id), states[id]?.isReady == true else { return }
        do {
            models[id] = try await backend.models()
            refusals[id] = nil
        } catch AgentError.unauthorized(let refused) where refused.usesKey {
            refusals[id] = L("O serviço não aceitou esta chave.", "The service did not accept this key.")
        } catch {
            // Offline or a slow agent: the choice already made still works, only the names are missing.
        }
    }

    private func backend(_ id: BackendID) -> (any AgentBackend)? { backends.first { $0.id == id } }

    // MARK: - Keys

    func edit(_ id: BackendID?) {
        editing = id
        draft = ""
        draftProblem = nil
        stuckKey = nil
    }

    /// Whether what was typed can be this provider's key. Explains the problem when it cannot.
    func checkDraft() -> Bool {
        guard let id = editing, !KeyCheck.clean(draft).isEmpty else { return false }
        draftProblem = KeyCheck.problem(with: draft, for: id)
        return draftProblem == nil
    }

    func saveDraft() async {
        guard let id = editing, !isSaving, checkDraft() else { return }
        let key = KeyCheck.clean(draft)
        isSaving = true
        defer { isSaving = false }
        guard await Self.store(key, for: id, in: secrets) else {
            draftProblem = L("Não deu para salvar nas Chaves do macOS.", "Could not save it in the macOS Keychain.")
            return
        }
        refusals[id] = nil
        edit(nil)
        await checkAgain(id)
    }

    /// Purposes that used this provider go back to automatic, or they would fail without the key.
    func removeKey(of id: BackendID) async {
        let isGone = await Self.store(nil, for: id, in: secrets)
        stuckKey = isGone ? nil : id
        guard isGone else { return }
        refusals[id] = nil
        models[id] = nil
        settings.settings.ai.models = settings.settings.ai.models.filter { $0.value.backend != id }
        await checkAgain(id)
    }

    /// The Keychain can take a while to answer, so it is never called on the main thread.
    @concurrent
    private nonisolated static func store(_ key: String?, for id: BackendID, in secrets: any SecretStore) async -> Bool {
        do {
            try secrets.setSecret(key, for: id.rawValue)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Choosing

    /// The assistant uses this provider from now on, with its default model.
    func use(_ id: BackendID) {
        guard settings.settings.ai.models[.assistant]?.backend != id else { return }
        settings.settings.ai.models[.assistant] = ModelRef(backend: id, model: "")
    }
}
