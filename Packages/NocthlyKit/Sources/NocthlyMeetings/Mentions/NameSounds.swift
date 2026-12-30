import Foundation

/// Spelling-independent forms of names, for Portuguese and English speech recognition.
enum NameSounds {
    /// A rough key: words that sound alike share it. "thiago" and "tiago", "matheus" and "mateus", "wesley" and "uesley".
    /// - Parameter word: folded with `SpeechText.fold`.
    static func key(_ word: String) -> String {
        let letters = collapsed(Array(word.filter { $0.isASCII && $0.isLetter }))
        var key: [Character] = []
        var index = 0
        while index < letters.count {
            let letter = letters[index]
            let next = index + 1 < letters.count ? letters[index + 1] : nil
            let afterNext = index + 2 < letters.count ? letters[index + 2] : nil
            let isBeforeSoftVowel = next.map { "eiy".contains($0) } ?? false
            var consumed = 1
            switch letter {
            case "p" where next == "h": key.append("f"); consumed = 2
            case "s" where next == "h": key.append("x"); consumed = 2
            case "c" where next == "h":
                // "Christian" is not said like "Charles".
                key.append(afterNext == "r" ? "k" : "x")
                consumed = 2
            case "c" where next == "k": key.append("k"); consumed = 2
            case "l" where next == "h", "n" where next == "h": key += [letter, "i"]; consumed = 2
            case "q" where next == "u" && (afterNext.map { "eiy".contains($0) } ?? false): key.append("k"); consumed = 2
            case "g" where next == "u" && (afterNext.map { "eiy".contains($0) } ?? false): key.append("g"); consumed = 2
            case "d" where next == "j": key.append("j"); consumed = 2
            case "o" where next == "u": key.append("o"); consumed = 2
            case "q": key.append("k")
            case "c": key.append(isBeforeSoftVowel ? "s" : "k")
            case "g": key.append(isBeforeSoftVowel ? "j" : "g")
            case "z": key.append("s")
            case "w": key.append("u")
            case "y": key.append("i")
            case "h": break
            case "m" where next.map(isConsonant) ?? true: key.append("n")
            case "l" where next.map(isConsonant) ?? true: key.append("u")
            default: key.append(letter)
            }
            index += consumed
        }
        if key.count > 3 {
            if key.hasSuffix("ei") || key.hasSuffix("ie") { key.removeLast(2); key.append("i") }
            else if key.last == "e" { key[key.count - 1] = "i" }
            else if key.last == "o" { key[key.count - 1] = "u" }
        }
        return String(collapsed(key))
    }

    /// Keys a name can be heard as, counting what a recogniser of the other language writes: "ryan" → "rian", "raian".
    static func keys(for name: String) -> Set<String> {
        var spellings: Set<String> = [name]
        if let group = sameName.first(where: { $0.contains(name) }) { spellings.formUnion(group) }
        for spelling in spellings {
            let letters = Array(spelling)
            guard letters.count >= 3 else { continue }
            if let index = letters.firstIndex(of: "y"), index > 0, index < letters.count - 1 {
                spellings.insert(replacing(index, in: letters, with: "ai"))
            }
            if let index = letters.firstIndex(where: isVowel), index < letters.count - 1 {
                let next = letters[index + 1]
                let isOpen = index + 2 < letters.count && isConsonant(next) && "eo".contains(letters[index + 2])
                if letters[index] == "i", isVowel(next) || isOpen { spellings.insert(replacing(index, in: letters, with: "ai")) }
                if letters[index] == "a", index > 0, isOpen { spellings.insert(replacing(index, in: letters, with: "ei")) }
            }
            if letters[0] == "w" { spellings.insert(replacing(0, in: letters, with: "v")) }
            if letters[0] == "s", isConsonant(letters[1]), letters[1] != "h" { spellings.insert("e" + spelling) }
        }
        return Set(spellings.map(key))
    }

    /// The closing vowel tells "Daniel" from "Daniela" and "Raian" from "Raiane".
    static func ending(of key: String) -> Character? { key.last.flatMap { isVowel($0) ? $0 : nil } }

    private static func isVowel(_ letter: Character) -> Bool { "aeiouy".contains(letter) }
    private static func isConsonant(_ letter: Character) -> Bool { !isVowel(letter) }

    private static func collapsed(_ letters: [Character]) -> [Character] {
        var result: [Character] = []
        for letter in letters {
            if letter == result.last {
                if letter == "e" { result[result.count - 1] = "i" }
                if letter == "o" { result[result.count - 1] = "u" }
            } else {
                result.append(letter)
            }
        }
        return result
    }

    private static func replacing(_ index: Int, in letters: [Character], with text: String) -> String {
        String(letters[..<index]) + text + String(letters[(index + 1)...])
    }

    /// Spellings recognisers use for one name that no rule predicts.
    private static let sameName: [Set<String>] = [
        ["felipe", "filipe", "philipe", "phelipe", "fellipe", "filipi"],
        ["michael", "maicon", "maikon", "maycon", "maykon", "maicol", "maiquel", "maiko"],
        ["jonathan", "jhonatan", "jonatan", "johnatan", "jonatas"],
        ["william", "wilian", "willian", "uiliam", "uilian", "guilliam"],
        ["wesley", "ueslei", "uesley", "oeslei", "veslei"],
        ["washington", "uoxinton", "uoshington"],
        ["john", "jon", "djon", "jhon"],
        ["sean", "shawn", "shaun", "xon"],
        ["geoffrey", "jeffrey", "jeff", "djefri"],
        ["stephen", "steven", "estiven", "istiven"],
        ["stephanie", "estefani", "estefany", "stefany", "istefani"],
        ["catherine", "katherine", "kathryn", "ketrin", "ketlin"],
        ["caitlin", "kaitlyn", "katelyn", "keitlin"],
        ["david", "deivid", "deividi"],
        ["isaac", "isaque", "aizac", "aisaque"],
        ["jennifer", "genifer", "djenifer"],
        ["kevin", "quevin", "quevim"],
        ["george", "djordj", "jorgi"],
        ["hugo", "ugo", "iugo"],
        ["zoe", "zoi", "zoey"],
        ["siobhan", "shivon", "chevonne", "xivon"],
        ["niamh", "neve", "niv"],
        ["nguyen", "nuien", "uin"],
        ["joaquin", "joaquim", "uaquin"],
        ["heitor", "eitor", "hector"],
        ["enzo", "enso", "henzo"],
    ]
}

private extension [Character] {
    func hasSuffix(_ suffix: String) -> Bool { count >= suffix.count && String(self.suffix(suffix.count)) == suffix }
}
