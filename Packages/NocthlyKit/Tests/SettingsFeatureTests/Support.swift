import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyShortcuts
@testable import SettingsFeature

/// Runs in one language and puts the previous one back. Must not suspend: the language is shared by the process.
@MainActor
func inLanguage<Value>(_ language: AppLanguage, _ body: () -> Value) -> Value {
    let previous = AppLanguage.current
    AppLanguage.current = language
    defer { AppLanguage.current = previous }
    return body()
}

/// What the tests change and read. Everything runs on the main actor.
@MainActor
final class FakeSystem: SystemActions {
    var stealthStatus: StealthStatus = .inconclusive(reason: "?")
    var probeResult: StealthStatus = .hidden
    var probes = 0
    var folder: URL?
    var isPinnedWhilePicking: (() -> Bool)?
    var wasPinned: Bool?
    var refusesLogin = false
    var launchesAtLogin: Bool?
    var opened: [URL] = []
    var copied: [String] = []

    struct Refused: LocalizedError { var errorDescription: String? { "refused" } }

    func runStealthProbe() async -> StealthStatus {
        probes += 1
        return probeResult
    }
    func setLaunchAtLogin(_ enabled: Bool) throws {
        if refusesLogin { throw Refused() }
        if launchesAtLogin != nil { launchesAtLogin = enabled }
    }
    func pickFolder(prompt: String) async -> URL? {
        wasPinned = isPinnedWhilePicking?()
        return folder
    }
    func open(_ url: URL) { opened.append(url) }
    func copyToClipboard(_ text: String) { copied.append(text) }
    func copyImageToClipboard(_ png: Data) {}
    func pickImage() async -> URL? { nil }
    func revealInFinder(_ url: URL) {}
    func beginScreenshot() {}
    func beginRecording() {}
    func quit() {}
}

/// Ready once it has a key; lists its models only when the key is a right one.
struct KeyBackend: AgentBackend {
    static let goodKeys = ["right", "sk-ant-right"]
    let id: BackendID
    let secrets: any SecretStore
    var runsToolLoop: Bool { false }

    func availability() -> BackendAvailability {
        ((try? secrets.secret(for: id.rawValue)) ?? nil) == nil ? .needsKey : .ready(detail: nil)
    }
    func models() throws -> [ModelInfo] {
        guard let key = try secrets.secret(for: id.rawValue), Self.goodKeys.contains(key) else { throw AgentError.unauthorized(id) }
        return [ModelInfo(ref: ModelRef(backend: id, model: "m1"), name: "Model One")]
    }
    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> { AsyncThrowingStream { $0.finish() } }
}

/// The program of a subscription, whose person signs in after a while.
struct ProgramBackend: AgentBackend {
    let id: BackendID
    let asked = MutexBox(0)
    /// How many times it answers that nobody is signed in.
    let refusals: Int
    var runsToolLoop: Bool { true }

    func availability() -> BackendAvailability {
        asked.withLock { $0 += 1; return $0 > refusals ? .ready(detail: "Max") : .needsLogin(command: "claude auth login") }
    }
    func models() throws -> [ModelInfo] { [ModelInfo(ref: ModelRef(backend: id, model: ""), name: "Default")] }
    func stream(_ request: AgentRequest) -> AsyncThrowingStream<AgentEvent, any Error> { AsyncThrowingStream { $0.finish() } }
}

struct BrokenSecrets: SecretStore {
    struct Locked: Error {}
    func secret(for key: String) throws -> String? { throw Locked() }
    func setSecret(_ value: String?, for key: String) throws { throw Locked() }
}

final class FakePermissions: PermissionsService {
    let statuses: MutexBox<[PermissionKind: PermissionStatus]>
    let opened = MutexBox<[PermissionKind]>([])
    /// What each request answers.
    let answers: [PermissionKind: PermissionStatus]

    init(_ statuses: [PermissionKind: PermissionStatus], answers: [PermissionKind: PermissionStatus] = [:]) {
        self.statuses = MutexBox(statuses)
        self.answers = answers
    }
    func status(of kind: PermissionKind) -> PermissionStatus { statuses.withLock { $0[kind] ?? .notDetermined } }
    func request(_ kind: PermissionKind) -> PermissionStatus {
        let answer = answers[kind] ?? .granted
        statuses.withLock { $0[kind] = answer }
        return answer
    }
    func openSettings(for kind: PermissionKind) { opened.withLock { $0.append(kind) } }
}

final class FakeEraser: DataErasing {
    struct Busy: LocalizedError { var errorDescription: String? { "busy" } }
    let stored: MutexBox<StoredDataCount>
    let fails: Bool
    init(_ count: StoredDataCount, fails: Bool = false) {
        stored = MutexBox(count)
        self.fails = fails
    }
    func count() -> StoredDataCount { stored.withLock { $0 } }
    func erase(_ scope: DataScope) throws {
        if fails { throw Busy() }
        stored.withLock { if scope == .notes { $0.notes = 0 } else { $0 = StoredDataCount() } }
    }
}

struct FakeUpdates: UpdateChecking {
    struct Offline: LocalizedError { var errorDescription: String? { "offline" } }
    var result: Result<AppUpdate?, Offline>
    var currentVersion: String { "0.1.0" }
    func newerVersion() throws -> AppUpdate? { try result.get() }
}

@MainActor
func makeModel(_ change: (inout AppServices) -> Void = { _ in }) -> SettingsModel { makeModel(moving: nil, change) }

@MainActor
func makeModel(moving mover: StorageMover?, _ change: (inout AppServices) -> Void = { _ in }) -> SettingsModel {
    var services = AppServices.demo()
    services.meetingControl = DemoMeetingControl(live: nil)
    change(&services)
    return SettingsModel(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil), hotkeys: .inMemory(), mover: mover)
}

/// Lets tasks started by a model run, without waiting for the clock.
@MainActor
func settle(until isDone: () -> Bool) async {
    for _ in 0..<2000 where !isDone() { await Task.yield() }
}
