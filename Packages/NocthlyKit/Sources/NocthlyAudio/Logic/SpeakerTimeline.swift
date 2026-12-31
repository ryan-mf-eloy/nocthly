import Foundation

/// Who spoke when, from a diarizer's frame probabilities, and how to split text between speakers.
struct SpeakerTimeline: Sendable {
    struct Turn: Hashable, Sendable {
        var speaker: Int
        var start: TimeInterval
        var end: TimeInterval
    }

    struct Part: Hashable, Sendable {
        var speaker: Int?
        var utterance: Utterance
    }

    /// Meeting time of the diarizer's first frame.
    let origin: TimeInterval
    let frameDuration: TimeInterval
    private(set) var frames = 0
    private(set) var turns: [Turn] = []

    init(origin: TimeInterval, frameDuration: TimeInterval = 0.01) {
        self.origin = origin
        self.frameDuration = frameDuration
    }

    /// How far the speakers are known.
    var end: TimeInterval { origin + Double(frames) * frameDuration }

    /// - Parameter probabilities: `speakers` values per frame.
    mutating func append(probabilities: [Float], speakers: Int) {
        guard speakers > 0 else { return }
        for frame in 0..<probabilities.count / speakers {
            let row = probabilities[frame * speakers..<(frame + 1) * speakers]
            let start = end
            frames += 1
            guard let loudest = row.indices.max(by: { row[$0] < row[$1] }), row[loudest] > 0.5 else { continue }
            let speaker = loudest - row.startIndex
            if let last = turns.last, last.speaker == speaker, start - last.end < frameDuration / 2 {
                turns[turns.count - 1].end = end
            } else {
                turns.append(Turn(speaker: speaker, start: start, end: end))
            }
        }
    }

    /// Turns before `time` are not asked for again.
    mutating func forget(before time: TimeInterval) {
        turns.removeAll { $0.end < time }
    }

    /// The speaker with the most time in the range, looking a little around it when the range itself is silent.
    func speaker(from start: TimeInterval, to end: TimeInterval) -> Int? {
        for margin in [0, 0.3] {
            var time: [Int: TimeInterval] = [:]
            for turn in turns where turn.end > start - margin && turn.start < end + margin {
                time[turn.speaker, default: 0] += min(turn.end, end + margin) - max(turn.start, start - margin)
            }
            // The lowest number wins a tie, so the answer never depends on the dictionary's order.
            if let best = time.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }) { return best.key }
        }
        return nil
    }

    /// Splits an utterance where the speaker changes.
    func split(_ utterance: Utterance) -> [Part] {
        var parts: [Part] = []
        for word in utterance.words {
            let speaker = speaker(from: word.start, to: word.end)
            if let last = parts.indices.last, speaker == nil || [nil, speaker].contains(parts[last].speaker) {
                parts[last].utterance.words.append(word)
                parts[last].speaker = parts[last].speaker ?? speaker
            } else {
                parts.append(Part(speaker: speaker, utterance: Utterance(words: [word])))
            }
        }
        return Self.absorbFragments(parts)
    }

    /// A word or two attributed to somebody else inside a sentence is an error more often than an interruption.
    private static func absorbFragments(_ parts: [Part]) -> [Part] {
        var result: [Part] = []
        for part in parts {
            guard let last = result.indices.last else {
                result.append(part)
                continue
            }
            let previousIsFragment = result.count == 1 && result[last].utterance.words.count < 3
            if previousIsFragment { result[last].speaker = part.speaker }
            if part.utterance.words.count < 3 || result[last].speaker == part.speaker {
                result[last].utterance.words += part.utterance.words
            } else {
                result.append(part)
            }
        }
        return result
    }
}
