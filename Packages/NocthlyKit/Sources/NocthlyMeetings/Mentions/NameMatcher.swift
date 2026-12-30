import Foundation

/// Finds the user's name in recognised speech. Cheap enough for every volatile result.
struct NameMatcher: Sendable {
    struct Match: Hashable, Sendable {
        /// What the recogniser wrote.
        var heard: String
        /// Positions in `SpeechText.words`.
        var words: Range<Int>
    }

    private struct Name: Sendable {
        var folded: String
        var wordCount: Int
        var keys: Set<String>
        /// "Mark", "Clara": the word alone says nothing.
        var isOrdinaryWord: Bool
    }

    private let names: [Name]
    private let otherPeople: Set<String>

    /// `nil` when there is no name to listen for.
    init?(people: MeetingPeople) {
        let titles: Set<String> = ["dr", "dra", "sr", "sra", "mr", "mrs", "ms", "prof", "profa"]
        let userWords = SpeechText.words(in: people.userName).map(\.folded).filter { !titles.contains($0) }
        var spoken = [Array(userWords.prefix(1))]
        // "Ana Paula Souza" is called "Ana", "Ana Paula" or everything.
        if userWords.count > 2 { spoken.append(Array(userWords.prefix(2))) }
        if userWords.count > 1 { spoken.append(userWords) }
        spoken += people.aliases.map { SpeechText.words(in: $0).map(\.folded) }

        var seen: Set<String> = []
        names = spoken.compactMap { words in
            let folded = words.joined()
            guard folded.count >= 2, seen.insert(words.joined(separator: " ")).inserted else { return nil }
            return Name(
                folded: folded, wordCount: words.count, keys: NameSounds.keys(for: folded),
                isOrdinaryWord: words.count == 1 && WordLists.ordinary.contains(folded)
            )
        }
        guard !names.isEmpty else { return nil }
        let own = Set(names.map(\.folded) + userWords)
        otherPeople = Set(people.attendees.compactMap { SpeechText.words(in: $0).first?.folded }).subtracting(own)
    }

    func matches(in text: String) -> [Match] { matches(in: SpeechText.words(in: text)) }

    func matches(in words: [SpokenWord]) -> [Match] {
        // Without capitals or punctuation the recogniser gives no hint about proper names.
        let isCased = words.contains { $0.isCapitalized || $0.after != nil }
        var matches: [Match] = []
        var index = 0
        while index < words.count {
            if let length = names.compactMap({ self.length(of: $0, at: index, in: words, isCased: isCased) }).max() {
                let range = index..<(index + length)
                matches.append(Match(heard: words[range].map { String($0.raw) }.joined(separator: " "), words: range))
                index += length
            } else {
                index += 1
            }
        }
        return matches
    }

    /// How many words the name takes at this position, or `nil` when it is not there.
    private func length(of name: Name, at index: Int, in words: [SpokenWord], isCased: Bool) -> Int? {
        // Recognisers join ("Anapaula") and split ("Rai an") names.
        for length in (1...(name.wordCount + 1)).reversed() where index + length <= words.count {
            let window = words[index..<(index + length)]
            guard window.dropLast().allSatisfy({ $0.after == nil || $0.after == "-" }) else { continue }
            let heard = window.map(\.folded).joined()
            if length == name.wordCount, heard == name.folded {
                if name.isOrdinaryWord, !isCalled(words, at: index, isCased: isCased) { continue }
                return length
            }
            if name.isOrdinaryWord { continue }
            if length > name.wordCount {
                let areOrdinary = window.allSatisfy { WordLists.ordinary.contains($0.folded) }
                if heard.count >= 5, !areOrdinary, name.keys.contains(NameSounds.key(heard)) { return length }
            } else if !otherPeople.contains(heard), soundsLike(name, heard: heard, word: window.first, isCased: isCased) {
                return length
            }
        }
        return nil
    }

    private func soundsLike(_ name: Name, heard: String, word: SpokenWord?, isCased: Bool) -> Bool {
        guard heard.count >= 3, !WordLists.ordinary.contains(heard) else { return false }
        let key = NameSounds.key(heard)
        if name.keys.contains(key) { return true }
        // From here on it is a guess: another real name, or a lowercase word in cased text, is not the user.
        // Three letters leave nothing to guess with.
        guard name.folded.count > 3, !WordLists.givenNames.contains(heard), !isCased || word?.isCapitalized == true
        else { return false }
        return name.keys.contains { candidate in
            let length = min(candidate.count, key.count)
            let allowed = switch length {
            case ..<4: 0
            case 4...6: 1
            case 7...9: 2
            default: 3
            }
            guard allowed > 0, abs(candidate.count - key.count) <= allowed,
                  NameSounds.ending(of: candidate) == NameSounds.ending(of: key),
                  length > 6 || candidate.first == key.first
            else { return false }
            return SpeechText.editDistance(candidate, key) <= allowed
        }
    }

    /// Signs that a word such as "mark" or "clara" is a person here.
    private func isCalled(_ words: [SpokenWord], at index: Int, isCased: Bool) -> Bool {
        let word = words[index]
        let next = index + 1 < words.count && words[index + 1].sentence == word.sentence ? words[index + 1] : nil
        if isCased, word.isCapitalized, !word.startsSentence { return true }
        // "What do you think, mark?" and "Mark, can you…"
        let isSetApart = word.after.map { ",?!:".contains($0) } ?? (next == nil)
        if isSetApart, word.startsSentence || word.before == "," { return true }
        guard word.startsSentence, let next else { return false }
        return Self.openers.contains(next.folded)
    }

    /// Words that start a question to the person just named.
    private static let openers: Set<String> = [
        "what", "how", "when", "where", "why", "who", "which", "can", "could", "do", "did", "are", "have", "any",
        "que", "qual", "quais", "quanto", "quantos", "como", "quando", "onde", "voce", "consegue", "poderia", "tem", "tudo",
    ]
}
