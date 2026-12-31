import Foundation
import NocthlyCore
import Observation

/// Looks for a new version, only when the person asks.
@Observable
final class UpdatesModel {
    enum State: Equatable {
        case idle, checking, upToDate
        case available(AppUpdate)
        case failed(String)
    }

    private(set) var state: State = .idle
    @ObservationIgnored private let checker: any UpdateChecking

    init(checker: any UpdateChecking) { self.checker = checker }

    var version: String { L("Versão \(checker.currentVersion)", "Version \(checker.currentVersion)") }

    func check() async {
        guard state != .checking else { return }
        state = .checking
        do {
            state = try await checker.newerVersion().map(State.available) ?? .upToDate
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
