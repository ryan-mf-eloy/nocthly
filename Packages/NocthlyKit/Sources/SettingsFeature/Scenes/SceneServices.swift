import Foundation
import NocthlyCore
import NocthlyDemo

// Services frozen in the states the demo ones do not have.

struct ScenePermissions: PermissionsService {
    var statuses: [PermissionKind: PermissionStatus]
    var fallback: PermissionStatus = .notDetermined

    func status(of kind: PermissionKind) -> PermissionStatus { statuses[kind] ?? fallback }
    func request(_ kind: PermissionKind) -> PermissionStatus { status(of: kind) }
    func openSettings(for kind: PermissionKind) {}
}

final class SceneSystem: SystemActions {
    struct LoginRefused: LocalizedError {
        var errorDescription: String? { L("Permita o Nocthly em Itens de Início.", "Allow Nocthly in Login Items.") }
    }

    let stealthStatus: StealthStatus
    /// The self-test never ends.
    var isProbing = false

    init(_ stealthStatus: StealthStatus) { self.stealthStatus = stealthStatus }

    func runStealthProbe() async -> StealthStatus {
        if isProbing { try? await Task.sleep(for: .seconds(3600)) }
        return stealthStatus
    }

    func setLaunchAtLogin(_ enabled: Bool) throws { throw LoginRefused() }
    func open(_ url: URL) {}
    func copyToClipboard(_ text: String) {}
    func copyImageToClipboard(_ png: Data) {}
    func pickFolder(prompt: String) async -> URL? { nil }
    func pickImage() async -> URL? { nil }
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func beginRecording() {}
    func quit() {}
}

/// The Keychain is locked.
struct SceneSecrets: SecretStore {
    struct Locked: Error {}
    func secret(for key: String) throws -> String? { throw Locked() }
    func setSecret(_ value: String?, for key: String) throws { throw Locked() }
}

/// Takes no key.
struct SceneTranscriptionKeys: TranscriptionKeyTesting {
    func test(_ key: String, for engine: TranscriptionEngineID) async throws { throw CloudSpeechProblem.refusedKey }
}

/// Never finishes checking, refuses the key, or takes any.
struct SceneBackend: AgentBackend {
    enum Behaviour: Sendable { case checking, refusesKey, works }

    let id: BackendID
    let behaviour: Behaviour
    var runsToolLoop: Bool { false }

    func availability() async -> BackendAvailability {
        if behaviour == .checking { try? await Task.sleep(for: .seconds(3600)) }
        return .ready(detail: nil)
    }

    func models() async throws -> [ModelInfo] {
        guard behaviour == .works else { throw AgentError.unauthorized(id) }
        return DemoModels.of(id)
    }

    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> {
        AsyncThrowingStream { $0.finish(throwing: AgentError.unauthorized(id)) }
    }
}

struct SceneUpdates: UpdateChecking {
    struct Offline: LocalizedError {
        var errorDescription: String? {
            L("Não consegui consultar as versões. Tente de novo mais tarde.", "Could not check for new versions. Try again later.")
        }
    }

    var isOffline = false
    var currentVersion: String { "0.1.0" }

    func newerVersion() throws -> AppUpdate? {
        if isOffline { throw Offline() }
        return nil
    }
}

/// The apps of a Mac that has only what comes with it.
nonisolated enum SceneApps {
    static var all: [MacApp] {
        [
            MacApp(id: "com.apple.iCal", name: L("Calendário", "Calendar"), isOpen: true), MacApp(id: "com.apple.mail", name: "Mail", isOpen: true),
            MacApp(id: "com.apple.Safari", name: "Safari", isOpen: true), MacApp(id: "com.apple.AddressBook", name: L("Contatos", "Contacts")),
            MacApp(id: "com.apple.FaceTime", name: "FaceTime"), MacApp(id: "com.apple.MobileSMS", name: L("Mensagens", "Messages")),
            MacApp(id: "com.apple.Notes", name: L("Notas", "Notes")), MacApp(id: "com.apple.Passwords", name: L("Senhas", "Passwords")),
            MacApp(id: "com.apple.Terminal", name: "Terminal"),
        ]
    }
}
