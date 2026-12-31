import Foundation
import NocthlyCore
import NocthlyDesign
import Observation

/// The models the person can pick, and the one in use.
@Observable
final class ModelChoices {
    nonisolated struct Group: Equatable, Identifiable, Sendable {
        var backend: BackendID
        var models: [ModelInfo]
        var id: BackendID { backend }
    }

    /// Providers that answer now, with their models. `nil` until they were asked.
    private(set) var groups: [Group]?

    @ObservationIgnored private let backends: [any AgentBackend]
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var loadedAt: ContinuousClock.Instant?

    init(backends: [any AgentBackend], settings: SettingsStore) {
        self.backends = backends
        self.settings = settings
    }

    /// `nil` lets Nocthly choose.
    var selection: ModelRef? {
        get { settings.settings.ai.models[.assistant] }
        set { settings.settings.ai.models[.assistant] = newValue }
    }

    /// The level saved for the model in use. `nil` leaves it to the service.
    var effort: ReasoningEffort? {
        get { selection.flatMap { settings.settings.ai.efforts[$0] } }
        set { if let selection { settings.settings.ai.efforts[selection] = newValue } }
    }

    /// The model in use. Until its provider answered, only its name is known.
    var current: ModelInfo? {
        selection.map { ref in info(ref) ?? ModelInfo(ref: ref, name: name(of: ref)) }
    }

    /// Every provider, for the picker. While they are being asked, none is said to be missing.
    var providers: [NModelProvider] {
        backends.map { backend in
            NModelProvider(id: backend.id, name: backend.id.displayName, isReady: groups?.contains { $0.backend == backend.id } ?? true)
        }
    }

    func models(of backend: BackendID) async -> [ModelInfo] {
        if groups == nil { await load() }
        return groups?.first { $0.backend == backend }?.models ?? []
    }

    /// False only when it is known that nobody can answer.
    var canAnswer: Bool { groups?.isEmpty != true }

    var seesImages: Bool { selection.flatMap(info)?.supportsImages ?? true }

    /// Who will answer: the chosen one, or the first that is ready. `nil` until that is known.
    var answering: BackendID? {
        selection?.backend ?? BackendID.automaticOrder.first { id in groups?.contains { $0.backend == id } == true }
    }

    /// What it does with files. Until it is known, as the ones that open none.
    var support: FileSupport { FileSupport.of(answering ?? .claudeCLI) }

    var title: String { selection.map(name) ?? L("Automático", "Automatic") }

    func name(of model: ModelRef) -> String {
        if let info = info(model) { return info.name }
        return model.model.isEmpty ? model.backend.displayName : ModelInfo(ref: model, name: model.model).shortName
    }

    private func info(_ model: ModelRef) -> ModelInfo? {
        groups?.first { $0.backend == model.backend }?.models.first { $0.ref == model }
    }

    /// Asks every provider at once. The answer is kept for some minutes, since command-line agents take a moment.
    func load() async {
        guard await !isCurrent() else { return }
        let found = await withTaskGroup(of: Group?.self) { group in
            for backend in backends {
                group.addTask {
                    guard await backend.availability().isReady else { return nil }
                    let models = (try? await backend.models()) ?? []
                    // A provider that cannot list its models still answers with its own default.
                    let fallback = ModelInfo(ref: ModelRef(backend: backend.id, model: ""), name: backend.id.displayName)
                    return Group(backend: backend.id, models: models.isEmpty ? [fallback] : models)
                }
            }
            var ready: [Group] = []
            for await found in group { if let found { ready.append(found) } }
            return ready
        }
        guard !Task.isCancelled else { return }
        let order = backends.map(\.id)
        groups = found.sorted { (order.firstIndex(of: $0.backend) ?? 0) < (order.firstIndex(of: $1.backend) ?? 0) }
        loadedAt = .now
    }

    /// Looking for a key takes no time, so one added or removed in the settings counts at once.
    private func isCurrent() async -> Bool {
        guard let loadedAt, loadedAt.duration(to: .now) < .seconds(300), let groups, !groups.isEmpty else { return false }
        for backend in backends where !backend.id.usesSubscription {
            if await backend.availability().isReady != groups.contains(where: { $0.backend == backend.id }) { return false }
        }
        return true
    }
}
