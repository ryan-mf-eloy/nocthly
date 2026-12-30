import Foundation
import NocthlyCore

/// The language people speak in a meeting, which is the language of its summary, insights and answers.
struct SpokenLanguage: Hashable, Sendable {
    /// ISO 639-1.
    var code: String

    static let portuguese = SpokenLanguage(code: "pt")
    static let english = SpokenLanguage(code: "en")
    static let spanish = SpokenLanguage(code: "es")

    /// For prompts.
    var englishName: String {
        switch code {
        case "pt": "Brazilian Portuguese"
        case "en": "English"
        case "es": "Spanish"
        default: Locale(identifier: "en_US").localizedString(forLanguageCode: code) ?? code
        }
    }

    /// Text the app itself writes in this language. Languages without a translation read English.
    func pick(_ portuguese: String, _ english: String, _ spanish: String) -> String {
        switch code {
        case "pt": portuguese
        case "es": spanish
        default: english
        }
    }

    /// Counts everyday words of the languages the app writes in; otherwise trusts the configured locale.
    static func detect(in texts: some Sequence<String>, locale: String?) -> SpokenLanguage {
        let configured = locale.flatMap { $0.split(whereSeparator: { "-_".contains($0) }).first }
            .map { SpokenLanguage(code: $0.lowercased()) }
        var counts: [SpokenLanguage: Int] = [:]
        for text in texts {
            for word in SpeechText.words(in: text) {
                let spelled = word.raw.lowercased()
                for (language, words) in markers where words.contains(spelled) { counts[language, default: 0] += 1 }
            }
        }
        let ranked = counts.sorted { $0.value > $1.value }
        if let best = ranked.first, best.value >= 4, best.value > (ranked.dropFirst().first?.value ?? 0) { return best.key }
        return configured ?? (AppLanguage.current == .portuguese ? .portuguese : .english)
    }

    /// Words of one language that the others do not have, so Portuguese and Spanish do not blur.
    private static let markers: [SpokenLanguage: Set<String>] = [
        .portuguese: words("""
            não você vocês isso então também são estão gente muito em um uma os do da dos das na nas ao pelo pela com \
            mas já até só aí tá né vai vou fazer pra pro meu minha seu sua ele ela eles depois hoje amanhã ontem bom
            """),
        .english: words("""
            the and is are was were you we they he she it this that with for of to in on have has do does did not what \
            will would can could should about there but so if my your our just yeah okay from at be been
            """),
        .spanish: words("""
            el los las y con pero muy está están entonces eso lo del al usted ustedes nosotros es una qué cómo también \
            sí hay porque ahora hoy mañana ayer bueno hacer mi su él ella ellos después más
            """),
    ]

    private static func words(_ list: String) -> Set<String> {
        Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
    }
}
