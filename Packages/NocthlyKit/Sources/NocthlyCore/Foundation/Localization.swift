import Foundation
import Synchronization

/// Interface language. Both languages live at the call site, so a string cannot ship untranslated.
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case portuguese = "pt-BR"
    case english = "en"

    private static let storage = Mutex<AppLanguage>(.systemPreferred)

    /// Changing it does not redraw views by itself: the root view is keyed on the language.
    public static var current: AppLanguage {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    public static var systemPreferred: AppLanguage {
        preferred(from: Locale.preferredLanguages)
    }

    static func preferred(from identifiers: [String]) -> AppLanguage {
        (identifiers.first ?? "").lowercased().hasPrefix("pt") ? .portuguese : .english
    }

    public var locale: Locale { Locale(identifier: rawValue) }
}

/// The interface string for the current language: `L("Notas", "Notes")`.
public func L(_ portuguese: String, _ english: String) -> String {
    AppLanguage.current == .portuguese ? portuguese : english
}
