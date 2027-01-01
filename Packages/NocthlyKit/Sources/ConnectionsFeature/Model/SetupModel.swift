import Foundation
import NocthlyCore
import Observation

/// Connecting one service of the catalogue that needs something from the person: the guide, what was pasted, and how
/// the attempt is going.
@Observable
final class SetupModel {
    enum Phase: Equatable {
        case filling
        case connecting
        /// The browser is open.
        case waiting
        case failed(String)
        case done
    }

    var form: SetupForm
    private(set) var phase = Phase.filling
    /// The page of the guide. The last one is where the values go.
    private(set) var step: Int
    var steps: [SetupStep] { form.entry.steps }
    private let ways: [CatalogEntry]
    /// The one field. It empties itself as soon as it knows what was pasted.
    var paste = "" {
        didSet { if paste.count > oldValue.count + 5 { recognize() } }
    }
    /// Why what was pasted does not serve.
    private(set) var hint: String?
    private(set) var connectionID: UUID?
    /// A connection whose app at the company serves this one too. There is nothing to paste then, unless the company
    /// refuses the account in the browser, which nobody tells this app about.
    private(set) var lender: ConnectionConfig?
    /// Which of the pages to choose from the person wants.
    var choice = 0
    @ObservationIgnored var onDone: ((UUID) -> Void)?
    /// For a service that runs once for each vault of this Mac.
    let vaults: VaultPicker?
    private let connections: any ConnectionManaging
    /// Older attempts have nothing more to say.
    @ObservationIgnored private var attempt = 0
    /// Until the values are saved, the states tell of the time before them.
    @ObservationIgnored private var isFollowing = false
    /// The connection is among the states, so one that is no longer there has left.
    @ObservationIgnored private var wasSeen = false
    private let firstStep: Int

    init(form: SetupForm, lender: ConnectionConfig? = nil, connections: any ConnectionManaging, vaults: VaultPicker? = nil) {
        self.vaults = vaults
        self.form = form
        self.lender = lender
        self.connections = connections
        ways = [form.entry] + form.entry.ways
        connectionID = form.existing?.id
        // Who comes back to change a key knows the way, but may come for one that can do more.
        firstStep = form.existing == nil || form.entry.steps.contains { !$0.choices.isEmpty } ? 0 : max(form.entry.steps.count - 1, 0)
        step = firstStep
    }

    /// With an app that serves here already, the browser is all there is.
    func start() { if lender != nil { submit() } }

    /// A vault says its port and its key by itself.
    func connect(_ vault: LocalVault) {
        guard let vaults, !isBusy else { return }
        phase = .filling
        Task {
            guard let choice = await vaults.choose(vault), !isBusy else { return }
            if let connection = choice.connection {
                form.take(connection)
                connectionID = connection.id
            }
            (form.vault, form.port, form[.token]) = (choice.vault.name, String(choice.port), choice.key)
            submit()
        }
    }

    /// The guide after all, for an account that does not take the app of another one.
    func makeApp() {
        cancel()
        lender = nil
        step = 0
    }

    /// The ways of signing in besides this one. A connection that exists goes on with its own.
    var otherWays: [CatalogEntry] { isNew && phase != .done ? ways.filter { $0.auth != form.entry.auth } : [] }

    func use(_ way: CatalogEntry) {
        cancel()
        lender = nil
        form.use(way)
        (step, choice) = (0, 0)
        paste = ""
        hint = nil
        phase = .filling
    }

    /// Nothing can be changed or sent now.
    var isBusy: Bool {
        switch phase {
        case .connecting, .waiting, .done: true
        case .filling, .failed: false
        }
    }
    var isNew: Bool { form.existing == nil }
    var isAtTheEnd: Bool { step >= steps.count - 1 }
    var hasGuide: Bool { firstStep < steps.count - 1 }

    // MARK: The guide

    /// The page of the service is open, or the person has the values already.
    func advance(toEnd: Bool = false) { step = toEnd ? steps.count - 1 : min(step + 1, steps.count - 1) }

    var canGoBack: Bool { (step > firstStep || leadsToVaults) && !isBusy && lender == nil }

    /// The key was the other way, and the vaults are still there.
    private var leadsToVaults: Bool { vaults?.isManual == true && vaults?.vaults?.isEmpty == false }

    /// - Returns: whether there was a page before this one.
    func goBack() -> Bool {
        guard canGoBack else { return false }
        if step > firstStep { step -= 1 } else { vaults?.isManual = false }
        return true
    }

    // MARK: Pasting

    func has(_ input: CatalogEntry.Input) -> Bool { !form.value(input.kind).isEmpty }

    /// The value to paste now.
    var next: CatalogEntry.Input? { isComplete ? nil : form.entry.inputs.first { !has($0) } }

    /// The secret in the keychain goes on being used, unless the client is another one.
    private var isComplete: Bool {
        guard form.problems.isEmpty else { return false }
        guard case .oauthClient(let old, _) = form.existing?.auth, form.value(.clientID) != old else { return true }
        return !form.value(.clientSecret).isEmpty
    }

    private func recognize() {
        hint = nil
        if PastedValues.isForSites(paste) {
            hint = L("Este cliente é para sites. Crie um do tipo Desktop app.", "This client is for websites. Create one of the type Desktop app.")
            paste = ""
            return
        }
        var found = PastedValues.find(paste, for: form.entry.inputs)
        // A token says by itself which of the ways it is for.
        if found.isEmpty, let way = otherWays.first(where: { !PastedValues.find(paste, for: $0.inputs).isEmpty }) {
            found = PastedValues.find(paste, for: way.inputs)
            use(way)
            advance(toEnd: true)
        }
        guard !found.isEmpty else { return }
        for (kind, value) in found { form[kind] = value }
        paste = ""
        submitIfComplete()
    }

    /// Takes what is in the field as the next value, whatever it looks like: services change the shape of their keys.
    func accept() {
        let value = paste.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return submitIfComplete() }
        guard let input = next ?? form.entry.inputs.last else { return }
        let old = form[input.kind]
        form[input.kind] = value
        if let problem = form.problem(input) {
            hint = problem
            form[input.kind] = old
            return
        }
        hint = nil
        paste = ""
        submitIfComplete()
    }

    private func submitIfComplete() { if isComplete { submit() } }

    // MARK: The attempt

    func submit() {
        guard !isBusy, var connection = lender.map(form.build(with:)) ?? form.build() else { return }
        // A second try changes the same connection instead of leaving another behind.
        if let connectionID { connection.config.id = connectionID }
        connectionID = connection.config.id
        phase = .connecting
        isFollowing = false
        wasSeen = false
        attempt += 1
        Task { [connection, attempt, lender] in
            do {
                if let lender {
                    try await connections.save(connection.config, clientOf: lender.id)
                } else {
                    try await connections.save(connection.config, secret: connection.secret)
                }
                let state = await connections.currentStates().first { $0.id == connection.id }
                guard attempt == self.attempt else { return }
                isFollowing = true
                switch state?.status {
                case .connecting, .authorizing, .connected: follow(state)
                // Saving the same values again starts nothing.
                case .disconnected, .failed, nil: await connections.connect(id: connection.id)
                }
            } catch {
                if attempt == self.attempt { phase = .failed(error.localizedDescription) }
            }
        }
    }

    func follow(_ state: ConnectionState?) {
        guard isFollowing, let state, state.id == connectionID else { return }
        wasSeen = true
        switch state.status {
        case .connecting: phase = .connecting
        case .authorizing: phase = .waiting
        case .failed(let message): phase = .failed(message)
        case .disconnected: phase = .filling
        case .connected:
            isFollowing = false
            phase = .done
            onDone?(state.id)
        }
    }

    /// The connection of this attempt, once it left by itself.
    func vanished(from states: [ConnectionState]) -> UUID? {
        guard isNew, wasSeen, phase != .done, let connectionID, !states.contains(where: { $0.id == connectionID }) else { return nil }
        return connectionID
    }

    /// Stops the attempt. What was pasted stays, so trying again is one click.
    func cancel() {
        guard let connectionID else { return }
        attempt += 1
        phase = .filling
        isFollowing = false
        if isNew { self.connectionID = nil }
        wasSeen = false
        Task { [connections, isNew] in
            if isNew { try? await connections.remove(id: connectionID) } else { await connections.disconnect(id: connectionID) }
        }
    }
}
