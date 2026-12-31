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

    var message: String {
        switch state {
        case .idle: L("Pergunta ao GitHub só quando você aperta o botão.", "Asks GitHub only when you press the button.")
        case .checking: L("Perguntando ao GitHub…", "Asking GitHub…")
        case .upToDate: L("Você já tem a versão mais nova.", "You already have the newest version.")
        case .available(let update):
            L("A versão \(update.version) saiu. O download é feito na página do projeto.",
              "Version \(update.version) is out. You download it from the project's page.")
        case .failed(let reason): reason
        }
    }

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
