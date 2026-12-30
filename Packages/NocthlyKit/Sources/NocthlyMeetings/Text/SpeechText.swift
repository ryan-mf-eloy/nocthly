import Foundation

/// A word of recognised speech with what surrounds it.
struct SpokenWord: Hashable, Sendable {
    var raw: Substring
    /// Lowercase, without accents.
    var folded: String
    /// Index of the sentence the word belongs to.
    var sentence: Int
    var startsSentence: Bool
    /// Punctuation touching the word, ignoring spaces.
    var before: Character?
    var after: Character?

    var isCapitalized: Bool { raw.first?.isUppercase ?? false }
}

enum SpeechText {
    /// Lowercase without accents: "João" → "joao".
    static func fold(_ text: some StringProtocol) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        var scalars = String.UnicodeScalarView()
        for scalar in String(text).decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            scalars.append(contentsOf: scalar.properties.lowercaseMapping.unicodeScalars)
        }
        return String(scalars)
    }

    static func words(in text: String) -> [SpokenWord] {
        var words: [SpokenWord] = []
        var sentence = 0
        var isSentenceStart = true
        var punctuation: Character?
        var index = text.startIndex

        func isWordCharacter(_ character: Character) -> Bool { character.isLetter || character.isNumber }

        while index < text.endIndex {
            let character = text[index]
            if isWordCharacter(character) {
                var end = text.index(after: index)
                while end < text.endIndex {
                    if isWordCharacter(text[end]) {
                        end = text.index(after: end)
                    } else if text[end] == "." || text[end] == ",", text[text.index(before: end)].isNumber,
                              text.index(after: end) < text.endIndex, text[text.index(after: end)].isNumber {
                        // "0.8" and "1,5" are one word.
                        end = text.index(after: end)
                    } else {
                        break
                    }
                }
                words.append(SpokenWord(
                    raw: text[index..<end], folded: fold(text[index..<end]), sentence: sentence,
                    startsSentence: isSentenceStart, before: punctuation, after: nil
                ))
                isSentenceStart = false
                punctuation = nil
                index = end
                continue
            }
            if !character.isWhitespace || character.isNewline {
                if !words.isEmpty, words[words.count - 1].after == nil, punctuation == nil {
                    words[words.count - 1].after = character
                }
                punctuation = character
                if ".?!\n\r\n…".contains(character), !isSentenceStart {
                    sentence += 1
                    isSentenceStart = true
                }
            }
            index = text.index(after: index)
        }
        return words
    }

    /// Text reduced to what was said, for comparing two recognitions of the same audio.
    static func normalized(_ text: String) -> String {
        words(in: text).map(\.folded).joined(separator: " ")
    }

    static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Distance

    /// Edits (insert, delete, replace, swap neighbours) between two strings.
    static func editDistance(_ first: String, _ second: String) -> Int {
        let a = Array(first.unicodeScalars), b = Array(second.unicodeScalars)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var beforePrevious = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0...b.count)
        var current = previous
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                var best = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { best = min(best, beforePrevious[j - 2] + 1) }
                current[j] = best
            }
            (beforePrevious, previous, current) = (previous, current, beforePrevious)
        }
        return previous[b.count]
    }

    /// 0…1, by edits over the longer string.
    static func similarity(_ first: String, _ second: String) -> Double {
        let longest = max(first.unicodeScalars.count, second.unicodeScalars.count)
        return longest == 0 ? 1 : 1 - Double(editDistance(first, second)) / Double(longest)
    }

    /// How much of `needle` appears, in order, somewhere inside `haystack`: 1 when it is a substring.
    static func containment(of needle: String, in haystack: String) -> Double {
        let a = Array(needle.utf8), b = Array(haystack.utf8)
        guard !a.isEmpty else { return 1 }
        guard !b.isEmpty else { return 0 }
        // Edit distance where skipping the start and the end of the haystack is free.
        var previous = [Int](repeating: 0, count: b.count + 1)
        var current = previous
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return 1 - Double(previous.min() ?? a.count) / Double(a.count)
    }
}
