import Foundation

/// A piece of a word from a streaming recogniser. "▁" or a space marks the start of a word.
struct RecognizedToken: Hashable, Sendable {
    var text: String
    var start: TimeInterval
    var end: TimeInterval
}

struct RecognizedWord: Hashable, Sendable {
    /// With its leading space where the language uses one.
    var text: String
    var start: TimeInterval
    var end: TimeInterval
}

struct Utterance: Hashable, Sendable {
    var words: [RecognizedWord]
    var start: TimeInterval { words.first?.start ?? 0 }
    var end: TimeInterval { words.last?.end ?? 0 }
    var text: String { words.map(\.text).joined().trimmingCharacters(in: .whitespaces) }
}

/// Cuts an endless stream of tokens into sentences and pauses.
struct UtteranceBuilder: Sendable {
    /// Silence that ends an utterance.
    static let pause: TimeInterval = 0.9
    static let maximumLength: TimeInterval = 20

    private var words: [RecognizedWord] = []

    var openText: String { Utterance(words: words).text }
    var openRange: (start: TimeInterval, end: TimeInterval)? {
        words.isEmpty ? nil : (words[0].start, words[words.count - 1].end)
    }

    /// Adds new tokens and returns what is complete.
    /// - Parameter time: how far the recogniser has listened.
    mutating func add(_ tokens: [RecognizedToken], listenedUntil time: TimeInterval) -> [Utterance] {
        for token in tokens { append(token) }
        var finished: [Utterance] = []
        while let end = cut(at: time) {
            finished.append(Utterance(words: Array(words[..<end])))
            words.removeFirst(end)
        }
        return finished.filter { !$0.text.isEmpty }
    }

    /// Everything still open, when no more audio comes.
    mutating func flush() -> Utterance? {
        defer { words = [] }
        let utterance = Utterance(words: words)
        return utterance.text.isEmpty ? nil : utterance
    }

    private mutating func append(_ token: RecognizedToken) {
        let text = token.text.replacing("▁", with: " ")
        guard !text.isEmpty else { return }
        if text.hasPrefix(" ") || words.isEmpty || Self.standsAlone(text) {
            // The model may send the space on its own before a word that has one too.
            if let last = words.last, last.text.allSatisfy(\.isWhitespace) { words.removeLast() }
            words.append(RecognizedWord(text: text, start: token.start, end: token.end))
        } else {
            words[words.count - 1].text += text
            words[words.count - 1].end = max(words[words.count - 1].end, token.end)
        }
    }

    /// Chinese, Japanese and Thai have no spaces, so every token may be cut from the next.
    private static func standsAlone(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first else { return false }
        return switch first.value {
        case 0x0E00...0x0E7F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF: true
        default: false
        }
    }

    /// Number of words that form the first complete utterance.
    private func cut(at time: TimeInterval) -> Int? {
        guard let first = words.first, let last = words.last else { return nil }
        for index in words.indices.dropLast() {
            let word = words[index], next = words[index + 1]
            if next.start - word.end >= Self.pause { return index + 1 }
            if Self.endsSentence(word.text), word.end - first.start >= 1 { return index + 1 }
            if next.end - first.start >= Self.maximumLength { return index + 1 }
        }
        return time - last.end >= Self.pause ? words.count : nil
    }

    private static func endsSentence(_ word: String) -> Bool {
        guard let last = word.last(where: { !"\"')]»”’".contains($0) }) else { return false }
        return ".!?…。！？".contains(last)
    }
}
