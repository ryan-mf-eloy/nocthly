import Foundation

/// The names and terms a recogniser should expect, for a meeting or for dictation.
public enum SpeechVocabulary {
    /// More than this and the recognisers begin to ignore the rest.
    public static let limit = 100

    /// Without what was already said in another way of writing it. How a term sounds is not here: that is how it comes out wrong.
    /// - Parameters:
    ///   - person: how they are called. Always first.
    ///   - others: who else may be mentioned. They take turns with the terms, because some recognisers only take the first few.
    ///   - terms: those of the project come before those of everywhere.
    public static func words(person: [String], others: [String] = [], terms: [GlossaryTerm]) -> [String] {
        let terms = (terms.filter { $0.projectID != nil } + terms.filter { $0.projectID == nil }).map(\.term)
        let shared = min(terms.count, others.count)
        let turns = zip(others, terms).flatMap { [$0, $1] } + others.dropFirst(shared) + terms.dropFirst(shared)
        var seen: Set<String> = [], words: [String] = []
        for word in person + turns {
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, seen.insert(word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).inserted else { continue }
            words.append(word)
            if words.count == limit { break }
        }
        return words
    }
}

extension AppServices {
    /// What dictation should expect to hear.
    /// - Parameter projectID: the one in use. `nil` is every one there is.
    public func vocabulary(_ settings: AppSettings, in projectID: UUID?) async -> [String] {
        let terms = (try? await glossary?.terms(in: projectID)) ?? []
        return SpeechVocabulary.words(person: [settings.general.userName] + settings.general.userAliases, terms: terms)
    }
}
