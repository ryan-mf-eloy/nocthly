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
    let steps: [SetupStep]
    /// The one field. It empties itself as soon as it knows what was pasted.
    var paste = "" {
        didSet { if paste.count > oldValue.count + 5 { recognize() } }
    }
    /// Why what was pasted does not serve.
    private(set) var hint: String?
    private(set) var connectionID: UUID?
    @ObservationIgnored var onDone: ((UUID) -> Void)?
    private let connections: any ConnectionManaging
    /// Older attempts have nothing more to say.
    @ObservationIgnored private var attempt = 0
    /// Until the values are saved, the states tell of the time before them.
    @ObservationIgnored private var isFollowing = false

    /// - Parameter clientID: of an app the person already made at the same company, which serves here too.
    init(form: SetupForm, clientID: String? = nil, connections: any ConnectionManaging) {
        self.form = form
        self.connections = connections
        steps = form.entry.steps
        connectionID = form.existing?.id
        // Who comes back to change a key knows the way.
        step = form.existing == nil && clientID == nil ? 0 : max(form.entry.steps.count - 1, 0)
        if let clientID, form.existing == nil { self.form[.clientID] = clientID }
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

    // MARK: The guide

    /// The page of the service is open, or the person has the values already.
    func advance(toEnd: Bool = false) { step = toEnd ? steps.count - 1 : min(step + 1, steps.count - 1) }

    var canGoBack: Bool { step > 0 && isNew && !isBusy }

    /// - Returns: whether there was a page before this one.
    func goBack() -> Bool {
        guard canGoBack else { return false }
        step -= 1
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
        let found = PastedValues.find(paste, for: form.entry.inputs)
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
        guard !isBusy, var connection = form.build() else { return }
        // A second try changes the same connection instead of leaving another behind.
        if let connectionID { connection.config.id = connectionID }
        connectionID = connection.config.id
        phase = .connecting
        isFollowing = false
        attempt += 1
        Task { [connection, attempt] in
            do {
                try await connections.save(connection.config, secret: connection.secret)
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

    /// Stops the attempt. What was pasted stays, so trying again is one click.
    func cancel() {
        guard let connectionID else { return }
        attempt += 1
        phase = .filling
        isFollowing = false
        if isNew { self.connectionID = nil }
        Task { [connections, isNew] in
            if isNew { try? await connections.remove(id: connectionID) } else { await connections.disconnect(id: connectionID) }
        }
    }
}
