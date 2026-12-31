import Foundation
import NocthlyCore
import Observation

/// The AI providers: what is ready, the keys and the models. Shared by the settings and the first run.
@Observable
final class ProvidersModel {
    /// `nil` while unknown.
    private(set) var states: [BackendID: BackendAvailability] = [:]
    private(set) var models: [BackendID: [ModelInfo]] = [:]
    /// Keys that were kept before and no longer work.
    private(set) var refusals: [BackendID: String] = [:]

    /// The provider whose key is being typed.
    private(set) var editing: BackendID?
    var draft = ""
    private(set) var draftProblem: String?
    private(set) var isSaving = false
    /// The Keychain did not let go of this provider's key.
    private(set) var stuckKey: BackendID?
    /// It has just begun to work, by something the person did here.
    private(set) var connected: BackendID?
    /// The person is signing in to this program, outside Nocthly.
    private(set) var signingIn: BackendID?
    /// The provider whose key is about to be removed.
    var removing: BackendID?
    var isAskingToRemove: Bool {
        get { removing != nil }
        set { if !newValue { removing = nil } }
    }

    @ObservationIgnored let backends: [any AgentBackend]
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let settings: SettingsStore
    /// How often a program is asked whether the person has signed in.
    @ObservationIgnored private let signInPace: Duration

    init(backends: [any AgentBackend], secrets: any SecretStore, settings: SettingsStore, signInPace: Duration = .seconds(3)) {
        self.signInPace = signInPace
        self.backends = backends
        self.secrets = secrets
        self.settings = settings
    }

    // MARK: - Reading

    /// The order the app itself tries them in.
    static let order: [BackendID] = [
        .claudeCLI, .codexCLI, .antigravityCLI, .anthropicAPI, .openAIAPI, .geminiAPI, .appleOnDevice,
    ]

    var ids: [BackendID] { Self.order.filter { id in backends.contains { $0.id == id } } }

    /// The makers of the providers there are.
    var families: [AIFamily] {
        let known = Set(backends.map { AIFamily($0.id) })
        return AIFamily.allCases.filter(known.contains)
    }

    func presentation(for family: AIFamily) -> FamilyPresentation {
        FamilyPresentation(family, states: states, checking: Set(ids.filter { states[$0] == nil }), refusals: refusals)
    }

    func isReady(_ id: BackendID) -> Bool { states[id]?.isReady == true && refusals[id] == nil }

    var ready: [BackendID] { ids.filter(isReady) }

    // MARK: - Checking

    /// Asks every provider at the same time and shows each answer as it comes.
    func load() async {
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

    /// For a picker, which can ask before the page has finished checking.
    func models(of id: BackendID) async -> [ModelInfo] {
        guard models[id] == nil else { return models[id] ?? [] }
        // Not checked yet is not the same as not ready.
        if states[id] == nil, let backend = backend(id) { states[id] = await backend.availability() }
        await loadModels(of: id)
        return models[id] ?? []
    }

    // MARK: - Signing in

    func waitForSignIn(to id: BackendID) {
        signingIn = id
        connected = nil
    }

    func stopWaiting() { signingIn = nil }

    /// Notices by itself when the person has signed in. Runs while the page is on screen, for as long as it is needed.
    func followSignIn() async {
        guard let id = signingIn, let backend = backend(id) else { return }
        // Someone who takes longer than five minutes gave up, or will press the button again.
        for _ in 0..<100 {
            do { try await Task.sleep(for: signInPace) } catch { return }
            let state = await backend.availability()
            guard !Task.isCancelled, signingIn == id else { return }
            guard state.isReady else { continue }
            states[id] = state
            connected = id
            // The page stops this task as soon as nobody is waited for, so that comes last.
            await loadModels(of: id)
            signingIn = nil
            return
        }
        signingIn = nil
    }

    // MARK: - Keys

    func edit(_ id: BackendID?) {
        editing = id
        draft = ""
        draftProblem = nil
        stuckKey = nil
        if id != nil { connected = nil }
    }

    /// Whether what was typed can be a key. Explains the problem when it cannot.
    func checkDraft() -> Bool {
        let pasted = PastedKey(draft)
        guard editing != nil, !pasted.text.isEmpty else { return false }
        draftProblem = pasted.mistake
        return draftProblem == nil
    }

    /// The key goes to the service that made it, whatever the field it was pasted in, and stays only if that service
    /// takes it: one that does not work must not replace one that does.
    /// - Returns: that service, or `nil` when nothing was saved.
    @discardableResult
    func saveDraft() async -> BackendID? {
        guard let field = editing, !isSaving, checkDraft() else { return nil }
        let pasted = PastedKey(draft)
        guard let backend = pasted.owner.flatMap(backend) ?? backend(field) else { return nil }
        let owner = backend.id
        isSaving = true
        defer { isSaving = false }
        let previous = await Self.stored(for: owner, in: secrets)
        guard await Self.store(pasted.text, for: owner, in: secrets) else {
            draftProblem = L("Não deu para salvar nas Chaves do macOS.", "Could not save it in the macOS Keychain.")
            return nil
        }
        let state = await backend.availability()
        do {
            models[owner] = try await backend.models()
        } catch AgentError.unauthorized(let refused) where refused.usesKey {
            _ = await Self.store(previous, for: owner, in: secrets)
            // Another line may have been opened meanwhile.
            guard editing == field else { return nil }
            // Empty again, or the next one would be pasted after it.
            draft = ""
            draftProblem = L("O \(AIFamily(owner).name) não aceitou esta chave.", "\(AIFamily(owner).name) did not accept this key.")
            return nil
        } catch {
            // Offline, or slow: that is no reason to doubt the key.
        }
        states[owner] = state
        refusals[owner] = nil
        if editing == field { edit(nil) }
        if isReady(owner) { connected = owner }
        return owner
    }

    /// Purposes that used this provider go back to automatic, or they would fail without the key.
    func removeKey(of id: BackendID) async {
        let isGone = await Self.store(nil, for: id, in: secrets)
        stuckKey = isGone ? nil : id
        guard isGone else { return }
        refusals[id] = nil
        models[id] = nil
        settings.settings.ai.models = settings.settings.ai.models.filter { $0.value.backend != id }
        settings.settings.ai.efforts = settings.settings.ai.efforts.filter { $0.key.backend != id }
        if connected == id { connected = nil }
        await checkAgain(id)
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
