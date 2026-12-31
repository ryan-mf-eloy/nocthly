import Foundation
import NocthlyCore
import Observation

/// What the settings of the clipboard show: how it is going, who is left out and what a shorter time would erase.
@Observable
final class ClipboardOptions {
    /// Fewer days were chosen, and some of what is stored would go at once.
    struct Shortening: Hashable, Sendable {
        var days: Int
        /// `nil` when the history could not be read.
        var count: Int?
    }

    private(set) var status: ClipboardStatus?
    /// `nil` until looked for.
    private(set) var apps: [MacApp]?
    /// The list of apps is open.
    var isChoosing = false {
        didSet { if !isChoosing { query = "" } }
    }
    /// Finds an app in the list.
    var query = ""
    var shortening: Shortening?
    var isShortening: Bool {
        get { shortening != nil }
        set { if !newValue { shortening = nil } }
    }

    /// Where the apps come from. The scenes and the tests bring their own.
    @ObservationIgnored var find: @Sendable () async -> [MacApp]
    @ObservationIgnored private let service: any ClipboardService
    @ObservationIgnored private let clips: any ClipsRepository
    @ObservationIgnored private let settings: SettingsStore

    init(services: AppServices, settings: SettingsStore) {
        let service = services.clipboard
        self.service = service
        self.settings = settings
        clips = services.clips
        find = { await MacApps.all { service.alwaysLeavesOut($0) } }
    }

    // MARK: - How it is going

    func watch() async {
        for await status in service.status() { self.status = status }
    }

    /// - Parameter time: `nil` is until the person says so.
    func pause(for time: TimeInterval?) { service.pause(until: time.map { Date(timeIntervalSinceNow: $0) }) }
    func resume() { service.resume() }
    func openSystemSettings() { service.openSettings() }

    // MARK: - For how long

    nonisolated static let choices = [1, 7, 30, 0]

    /// What is already too old for it goes at once, so that is asked first.
    func keep(for days: Int, now: Date = Date()) async {
        let current = settings.settings.clipboard.keepsDays
        guard days != current else { return }
        if days > 0, current == 0 || days < current {
            let limit = now.addingTimeInterval(-Double(days) * 86_400)
            let stored = try? await clips.clips(matching: "", kind: nil, limit: 5_000)
            let count = stored?.count { !$0.isPinned && $0.copiedAt < limit }
            guard count == 0 else { return shortening = Shortening(days: days, count: count) }
        }
        settings.settings.clipboard.keepsDays = days
    }

    func shorten(to days: Int) { settings.settings.clipboard.keepsDays = days }

    // MARK: - Who is left out

    func load() async { apps = await find() }

    /// The password managers of this Mac.
    var always: [MacApp] { (apps ?? []).filter { service.alwaysLeavesOut($0.id) } }

    /// By the person, the first chosen first. One that is no longer installed keeps its place.
    var chosen: [MacApp] {
        settings.settings.clipboard.excludedApps.filter { !service.alwaysLeavesOut($0) }.map { id in
            apps?.first { $0.id == id } ?? MacApp(id: id, name: id.split(separator: ".").last.map(String.init) ?? id)
        }
    }

    /// What can be chosen, with the open ones first.
    var candidates: (open: [MacApp], others: [MacApp]) {
        let words = Self.words(in: query)
        let all = (apps ?? []).filter { app in
            guard !service.alwaysLeavesOut(app.id) else { return false }
            let name = Self.words(in: app.name)
            return words.allSatisfy { word in name.contains { $0.hasPrefix(word) } }
        }
        return (all.filter(\.isOpen), all.filter { !$0.isOpen })
    }

    private static func words(in text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }
    }

    func isLeftOut(_ app: MacApp) -> Bool { settings.settings.clipboard.excludedApps.contains(app.id) }

    func toggle(_ app: MacApp) {
        if remove(app) == nil { settings.settings.clipboard.excludedApps.append(app.id) }
    }

    /// - Returns: where it was, to put it back. `nil` when it was not there.
    @discardableResult
    func remove(_ app: MacApp) -> Int? {
        guard let index = settings.settings.clipboard.excludedApps.firstIndex(of: app.id) else { return nil }
        settings.settings.clipboard.excludedApps.remove(at: index)
        return index
    }

    func putBack(_ app: MacApp, at index: Int) {
        guard !isLeftOut(app) else { return }
        settings.settings.clipboard.excludedApps.insert(app.id, at: min(index, settings.settings.clipboard.excludedApps.count))
    }
}
