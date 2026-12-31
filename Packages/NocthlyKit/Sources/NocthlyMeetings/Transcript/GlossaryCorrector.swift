import Foundation
import NocthlyCore

/// Writes a term of the glossary where the recogniser wrote how it sounds. Only whole words, whatever their accents and
/// capitals, and only what the person said the term sounds like: everything else stays as it was heard.
struct GlossaryCorrector: Sendable {
    private struct Entry {
        var words: [String]
        /// `nil` for a term that is already right, so that a sound inside it is left alone.
        var term: String?
    }

    /// By their first word, the longest first.
    private var entries: [String: [Entry]] = [:]

    init(_ terms: [GlossaryTerm] = []) {
        // Two terms can sound the same. The one of the project is meant.
        let terms = terms.filter { $0.projectID != nil } + terms.filter { $0.projectID == nil }
        var seen: Set<[String]> = []
        func add(_ text: String, writing term: String?) {
            let words = SpeechText.words(in: text).map(\.folded)
            guard let first = words.first, seen.insert(words).inserted else { return }
            entries[first, default: []].append(Entry(words: words, term: term))
        }
        for term in terms {
            let written = SpeechText.tidy(term.term)
            guard !written.isEmpty else { continue }
            for sound in term.sounds { add(sound, writing: written) }
        }
        for term in terms { add(term.term, writing: nil) }
        for key in entries.keys { entries[key]?.sort { $0.words.count > $1.words.count } }
    }

    func correct(_ text: String) -> String {
        guard !entries.isEmpty else { return text }
        let words = SpeechText.words(in: text)
        var result = "", copied = text.startIndex, index = 0
        while index < words.count {
            guard let entry = entries[words[index].folded]?.first(where: { matches($0, in: words, at: index, of: text) }) else {
                index += 1
                continue
            }
            let last = index + entry.words.count - 1
            if let term = entry.term {
                result += text[copied..<words[index].raw.startIndex] + term
                copied = words[last].raw.endIndex
            }
            index = last + 1
        }
        return copied == text.startIndex ? text : result + text[copied...]
    }

    private func matches(_ entry: Entry, in words: [SpokenWord], at index: Int, of text: String) -> Bool {
        guard index + entry.words.count <= words.count else { return false }
        return entry.words.indices.allSatisfy { step in
            guard words[index + step].folded == entry.words[step] else { return false }
            guard step > 0 else { return true }
            // Said in one breath: a comma or a full stop between them makes them two things.
            return text[words[index + step - 1].raw.endIndex..<words[index + step].raw.startIndex].allSatisfy { " -\u{A0}".contains($0) }
        }
    }
}
