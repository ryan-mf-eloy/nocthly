import Foundation
import NocthlyCore
import Observation

/// Connecting one service of the catalogue: what is filled in, and how the attempt is going.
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
    /// Problems only show up after the first try.
    private(set) var showsProblems = false
    private(set) var connectionID: UUID?
    @ObservationIgnored var onDone: ((UUID) -> Void)?
    private let connections: any ConnectionManaging
    /// Older attempts have nothing more to say.
    @ObservationIgnored private var attempt = 0
    /// Until the values are saved, the states tell of the time before them.
    @ObservationIgnored private var isFollowing = false

    init(form: SetupForm, connections: any ConnectionManaging) {
        self.form = form
        self.connections = connections
        connectionID = form.existing?.id
    }

    /// Nothing can be changed or sent now.
    var isBusy: Bool {
        switch phase {
        case .connecting, .waiting, .done: true
        case .filling, .failed: false
        }
    }
    var isNew: Bool { form.existing == nil }

    func problem(_ input: CatalogEntry.Input) -> String? { showsProblems ? form.problem(input) : nil }

    func submit() {
        guard !isBusy else { return }
        showsProblems = true
        guard var connection = form.build() else { return }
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

    /// Gives up. A connection that never worked does not stay on the list.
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
