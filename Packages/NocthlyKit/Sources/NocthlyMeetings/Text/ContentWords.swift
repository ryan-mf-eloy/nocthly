import Foundation

/// The words of a text that carry its subject, reduced to rough stems. Used to compare and to search.
struct ContentWords: Hashable, Sendable {
    private(set) var stems: Set<String> = []
    private(set) var numbers: Set<String> = []

    init(_ text: String) {
        for word in SpeechText.words(in: text) {
            if word.folded.first?.isNumber == true {
                numbers.insert(word.folded)
            } else if word.folded.count > 1, !Self.stopWords.contains(word.folded) {
                stems.insert(Self.stem(word.folded))
            }
        }
    }

    var isEmpty: Bool { stems.isEmpty && numbers.isEmpty }

    /// Cuts endings, so "lançar", "lançamento" and "lançado" meet. Crude, but the same for Portuguese and English.
    static func stem(_ folded: String) -> String {
        if folded.count <= 5 { return folded.count > 3 && folded.hasSuffix("s") ? String(folded.dropLast()) : folded }
        return String(folded.prefix(5))
    }

    /// 0…1. Texts that disagree on a number are never the same: "launch on the 14th" is not "launch on the 15th".
    func similarity(to other: ContentWords) -> Double {
        if !numbers.isEmpty, !other.numbers.isEmpty, numbers.isDisjoint(with: other.numbers) { return 0 }
        let total = stems.count + other.stems.count
        guard total > 0 else { return numbers == other.numbers ? 1 : 0 }
        return 2 * Double(stems.intersection(other.stems).count) / Double(total)
    }

    /// Part of this text's words found in the other.
    func coverage(by other: ContentWords) -> Double {
        stems.isEmpty ? 0 : Double(stems.intersection(other.stems).count) / Double(stems.count)
    }

    static let stopWords = Set("""
        a o as os um uma uns umas de do da dos das em no na nos nas num numa por pelo pela pelos pelas para pra pro pras pros \
        com sem sob sobre ate e ou mas que se como quando onde qual quais quem porque pois entao tambem ja nao sim so mais \
        menos muito muita muitos muitas pouco eu voce voces ele ela eles elas nos gente me te lhe meu minha meus minhas seu \
        sua seus suas nosso nossa este esta esse essa isso isto aquele aquela aquilo aqui ai la ali ser sou somos foi era \
        sao esta estao estou estava ter tem temos tinha tenho vai vou vamos vao ir fazer faz fica ficou ficar pode podem \
        poder tipo assim bem agora ainda aí ta ne tudo todo toda todos todas cada algum alguma alguns algumas outro outra \
        the an of to in on at by for from with about into and or but if then so as is are was were be been being am do does \
        did have has had will would can could should may might must it its this that these those there here we you he she \
        they i me my your our their his her him them us what which who whom when where why how not no yes just very also \
        some any all each more less much many other than too up out over under again going get got gonna like okay ok
        """.split(whereSeparator: \.isWhitespace).map { SpeechText.fold($0) })
}
