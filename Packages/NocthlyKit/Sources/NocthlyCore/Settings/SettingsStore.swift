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

    /// Why the last change could not be written. The change still works, but only until the app closes.
    public private(set) var saveProblem: String?

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let broadcaster = ChangeBroadcaster<AppSettings>()
    @ObservationIgnored private let shared: MutexBox<AppSettings>

    /// - Parameter fileURL: `nil` keeps the settings in memory, for tests and demos.
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        let loaded = fileURL.flatMap(Self.load) ?? AppSettings()
        settings = loaded
        shared = MutexBox(loaded)
        // A store in memory starts without a choice of its own, and several can exist at once.
        if fileURL != nil { applyLanguage() }
    }

    /// A file that cannot be understood, e.g. after a mistake while editing it, is kept beside the new one.
    private static func load(_ fileURL: URL) -> AppSettings? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        if let settings = try? JSONDecoder().decode(AppSettings.self, from: data) { return settings }
        let kept = fileURL.deletingPathExtension().appendingPathExtension("damaged.json")
        try? data.write(to: kept, options: .atomic)
        return nil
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
            if saveProblem != nil { saveProblem = nil }
        } catch {
            saveProblem = error.localizedDescription
        }
    }
}
