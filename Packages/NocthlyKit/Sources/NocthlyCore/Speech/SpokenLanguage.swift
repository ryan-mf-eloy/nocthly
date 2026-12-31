import Foundation

extension AppSettings {
    /// The language people speak in meetings and to the fields: the one of the meetings, else the one of the app as
    /// the Mac spells it, with its region.
    public var spokenLanguage: String {
        if let locale = meetings.locale { return locale }
        let language = AppLanguage.current.rawValue
        let prefix = String(language.prefix(2))
        return Locale.preferredLanguages.first { $0.lowercased().hasPrefix(prefix) } ?? language
    }
}
