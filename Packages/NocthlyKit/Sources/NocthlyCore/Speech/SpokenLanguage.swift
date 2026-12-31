import Foundation

extension AppSettings {
    /// The language people speak to the fields and in files: the chosen one, else the one of the app as the Mac spells it,
    /// with its region.
    public var spokenLanguage: String {
        if let locale = meetings.locale { return locale }
        let language = AppLanguage.current.rawValue
        let prefix = String(language.prefix(2))
        return Locale.preferredLanguages.first { $0.lowercased().hasPrefix(prefix) } ?? language
    }

    /// The language the next meeting begins with: the last one that was chosen in a meeting.
    public var meetingLanguage: String { meetings.lastLocale ?? spokenLanguage }
}

/// The languages offered for what is spoken.
public enum SpokenLanguages {
    public static let identifiers = [
        "pt-BR", "pt-PT", "en-US", "en-GB", "es-ES", "es-MX", "fr-FR", "de-DE", "it-IT", "ja-JP", "ko-KR", "zh-CN",
    ]

    /// With the one in use, even if it is not one of them.
    public static func identifiers(with current: String?) -> [String] {
        guard let current, !identifiers.contains(current) else { return identifiers }
        return identifiers + [current]
    }

    /// In the language of the interface, e.g. "Português (Brasil)".
    public static func name(of identifier: String) -> String {
        capitalized(AppLanguage.current.locale.localizedString(forIdentifier: identifier) ?? identifier)
    }

    /// Without the region, e.g. "Português".
    public static func shortName(of identifier: String) -> String {
        let code = Locale(identifier: identifier).language.languageCode?.identifier
        return code.flatMap { AppLanguage.current.locale.localizedString(forLanguageCode: $0) }.map(capitalized) ?? identifier
    }

    private static func capitalized(_ name: String) -> String { name.prefix(1).uppercased() + name.dropFirst() }
}
