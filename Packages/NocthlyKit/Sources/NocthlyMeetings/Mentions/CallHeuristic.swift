import Foundation

/// Decides without a model whether the user was asked something: the name together with a question.
enum CallHeuristic {
    /// The question, or `nil` when the words alone do not make it clear.
    static func question(in text: String, names: NameMatcher) -> String? {
        let words = SpeechText.words(in: text)
        for match in names.matches(in: words) {
            let sentence = words[match.words.lowerBound].sentence
            guard !isAboutUser(words, match.words), let asked = askedSentence(words, match.words, userNames: names) else { continue }
            return excerpt(of: text, words: words, sentences: sentence...asked)
        }
        return nil
    }

    /// "o Ryan vai mandar", "did Ryan send it": people talking about the user, not to the user.
    private static func isAboutUser(_ words: [SpokenWord], _ name: Range<Int>) -> Bool {
        let sentence = words[name.lowerBound].sentence
        if words[name.upperBound - 1].after == "'" || words[name.upperBound - 1].after == "’" { return true }
        let isSetApart = words[name.upperBound - 1].after.map { ",?!:".contains($0) } ?? false
        var before = words[..<name.lowerBound].filter { $0.sentence == sentence }
        if before.last?.after == "," { before = [] }
        if let previous = before.last?.folded {
            if aboutBefore.contains(previous) { return true }
            if previous == "o" || previous == "a" {
                // "E o Ryan, o que acha?" calls; "vi o Ryan" does not.
                let isOpening = before.dropLast().allSatisfy { ["e", "mas", "entao", "agora"].contains($0.folded) }
                if !(isOpening && isSetApart) { return true }
            }
        }
        let isThanks = words.contains { $0.sentence == sentence && thanks.contains($0.folded) }
        let hasQuestionMark = words.last { $0.sentence == sentence }?.after == "?"
        return isThanks && !hasQuestionMark
    }

    /// The sentence that holds the question, from the one with the name to two later.
    private static func askedSentence(_ words: [SpokenWord], _ name: Range<Int>, userNames: NameMatcher) -> Int? {
        let own = words[name.lowerBound].sentence
        let ownWords = words.filter { $0.sentence == own }
        let first = words[name.lowerBound], last = words[name.upperBound - 1]
        let after = words[name.upperBound...].filter { $0.sentence == own }

        let isSetApart = last.after.map { ",?!:.…".contains($0) } ?? after.isEmpty
        // "E o Ryan?" passed `isAboutUser`, so an article here opens the sentence.
        let opensCall = greetings.contains(previous(words, name)) || ["o", "a"].contains(previous(words, name))
        let isVocative = isSetApart && (first.startsSentence || first.before == "," || opensCall)
        let asksInOwn = ownWords.last?.after == "?" || containsCue(Array(after))
        var found: Int?
        if isVocative || (isSetApart && after.isEmpty && containsCue(ownWords)) {
            if asksInOwn || containsCue(ownWords) { found = own }
            // "Ryan? O que você acha?": the name alone is a question too, but the real one comes next.
            if found != nil, ownWords.count > name.count + 2 || containsCue(ownWords) { return own }
        } else if containsCue(Array(after.prefix(4))) {
            // "Ryan você consegue mandar", without a comma.
            return own
        } else {
            return nil
        }

        for sentence in (own + 1)...(own + 2) {
            let next = words.filter { $0.sentence == sentence }
            guard let opening = next.first else { return found }
            // "Ryan, valeu. Marina, o que você acha?"
            let opensWithName = opening.isCapitalized && opening.after == "," && !WordLists.ordinary.contains(opening.folded)
            if opensWithName, userNames.matches(in: next).isEmpty { return found }
            if next.last?.after == "?" || containsCue(next) { return sentence }
        }
        return found
    }

    private static func previous(_ words: [SpokenWord], _ name: Range<Int>) -> String {
        let index = name.lowerBound - 1
        return index >= 0 && words[index].sentence == words[name.lowerBound].sentence ? words[index].folded : ""
    }

    private static func containsCue(_ words: [SpokenWord]) -> Bool {
        let spoken = " " + words.map(\.folded).joined(separator: " ") + " "
        return cues.contains { spoken.contains(" \($0) ") }
    }

    private static func excerpt(of text: String, words: [SpokenWord], sentences: ClosedRange<Int>) -> String {
        let chosen = words.filter { sentences.contains($0.sentence) }
        guard let first = chosen.first, let last = chosen.last else { return text }
        var end = last.raw.endIndex
        while end < text.endIndex, ".?!…".contains(text[end]) { end = text.index(after: end) }
        return shortened(String(text[first.raw.startIndex..<end]))
    }

    /// Fits the notch, cutting between words.
    static func shortened(_ text: String, limit: Int = 280) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit)
        return (head.lastIndex(of: " ").map { String(head[..<$0]) } ?? String(head)) + "…"
    }

    private static let aboutBefore = list("""
        do da no na pro pra ao com pelo pela para sobre de que with about to from for by of does did is was has ask tell \
        told asked let if that because than like and
        """)

    private static let greetings = list("""
        oi ola ei opa e entao mas agora bom ok beleza alo hey hi hello so ok okay and but now well alright hoje fala
        """)

    private static let thanks = list("obrigado obrigada valeu parabens thanks thank congrats congratulations")

    /// Phrases that ask the listener for something, for recognisers that write no question marks.
    private static let cues: [String] = phrases("""
        o que voce|que voce acha|o que acha|que que voce|voce acha|voce pode|voce consegue|voce sabe|voce tem|voce viu|voce quer
        voce poderia|voce concorda|voce ta ai|voce esta ai|ta ai|esta ai|me ouve|consegue|poderia|pode falar|pode explicar
        pode mostrar|pode contar|pode dar|tem como|qual|quais|quanto|quantos|quantas|por que|cade|como esta|como estao|como ta
        como foi|como ficou|como voce|quando voce|quando a gente|quando sai|quando fica|onde esta|onde fica|alguma atualizacao
        alguma novidade|algum comentario|alguma duvida|conta pra|fala um pouco|fala pra|explica pra|da pra|concorda|sua opiniao
        seu lado|o que falta|what do you|what are you|what is|what s|what was|what about|what would|how do|how is|how are|how was
        how about|how much|how many|how long|when do|when is|when can|when will|where is|where are|why do|why is|who is
        can you|could you|would you|will you|do you|did you|are you|have you|were you|any update|any updates|any thoughts
        any news|any idea|your thoughts|your take|your view|want to|tell us|walk us through|over to you|you there|go ahead
        """)

    private static func phrases(_ text: String) -> [String] {
        text.split { (character: Character) -> Bool in character == "|" || character.isNewline }.map(String.init)
    }

    private static func list(_ text: String) -> Set<String> { Set(text.split(whereSeparator: \.isWhitespace).map(String.init)) }
}
