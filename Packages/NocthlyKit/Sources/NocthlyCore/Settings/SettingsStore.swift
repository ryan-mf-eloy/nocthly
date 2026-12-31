import Foundation
import Observation

/// The live settings. Views bind to it; services listen to `updates()` or read `snapshot`.
@MainActor
@Observable
public final class SettingsStore {
    public var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            if settings.general.language != oldValue.general.language { applyLanguage() }
            shared.withLock { $0 = settings }
            broadcaster.send(settings)
            save()
        }
    }

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let broadcaster = ChangeBroadcaster<AppSettings>()
    @ObservationIgnored private let shared: MutexBox<AppSettings>

    /// - Parameter fileURL: `nil` keeps the settings in memory, for tests and demos.
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        let loaded = fileURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
        settings = loaded
        shared = MutexBox(loaded)
        // A store in memory starts without a choice of its own, and several can exist at once.
        if fileURL != nil { applyLanguage() }
    }

    private func applyLanguage() { AppLanguage.current = settings.general.language ?? .systemPreferred }

    /// Thread-safe reader for code outside the main actor.
    public nonisolated var reader: @Sendable () -> AppSettings {
        { [shared] in shared.withLock { $0 } }
    }

    public nonisolated func updates() -> AsyncStream<AppSettings> { broadcaster.stream() }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(settings).write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Could not save settings: \(error)")
        }
    }
}
