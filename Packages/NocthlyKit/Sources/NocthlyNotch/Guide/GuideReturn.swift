import Foundation
import NocthlyCore

/// Where to open after macOS closed the app to give it the screen, so the person goes on from where they were.
nonisolated struct GuideReturn: Equatable, Sendable {
    var route: NotchRoute
    var date: Date

    /// Later than this they are doing something else.
    static let lasts: TimeInterval = 10 * 60

    func isFresh(at now: Date) -> Bool { (0..<Self.lasts).contains(now.timeIntervalSince(date)) }

    init(_ route: NotchRoute, at date: Date) {
        self.route = route
        self.date = date
    }

    /// Only the screen is kept, not which meeting or note was open.
    init?(_ stored: [String: Any]) {
        guard let date = stored["date"] as? Date, let name = stored["screen"] as? String else { return nil }
        let route: NotchRoute? = if name == "onboarding" {
            .onboarding
        } else if let section = stored["section"] as? String {
            SettingsSection(rawValue: section).map(NotchRoute.settings)
        } else {
            NotchRoute.Tab(rawValue: name).map(NotchRoute.init(tab:))
        }
        guard let route else { return nil }
        self.init(route, at: date)
    }

    var stored: [String: Any] {
        var stored: [String: Any] = ["date": date, "screen": route.tab?.rawValue ?? "onboarding"]
        if case .settings(let section) = route { stored["section"] = section.rawValue }
        return stored
    }

    private static let key = "guideReturn"

    static func save(_ value: GuideReturn?, in defaults: UserDefaults = .standard) {
        if let value { defaults.set(value.stored, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    /// Only once.
    static func take(at now: Date = .now, from defaults: UserDefaults = .standard) -> NotchRoute? {
        defer { defaults.removeObject(forKey: key) }
        return defaults.dictionary(forKey: key).flatMap(GuideReturn.init).flatMap { $0.isFresh(at: now) ? $0.route : nil }
    }
}
