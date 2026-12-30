import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAudio

/// Words of half a second with their pieces marked the way the model does it.
private func tokens(_ text: String, from start: TimeInterval) -> [RecognizedToken] {
    text.split(separator: " ").enumerated().map { index, word in
        RecognizedToken(
            text: "▁" + word, start: start + Double(index) * 0.5, end: start + Double(index) * 0.5 + 0.4
        )
    }
}

struct UtteranceBuilderTests {
    @Test func joinsPiecesIntoWords() {
        var builder = UtteranceBuilder()
        let pieces = [("▁reu", 0), ("ni", 0.1), ("ão", 0.2), ("▁", 0.4), ("▁hoje", 0.5), (",", 0.6)]
        let finished = builder.add(
            pieces.map { RecognizedToken(text: $0.0, start: $0.1, end: $0.1 + 0.1) }, listenedUntil: 0.8
        )
        #expect(finished.isEmpty)
        #expect(builder.openText == "reunião hoje,")
        #expect(builder.openRange?.start == 0)
        #expect(abs((builder.openRange?.end ?? 0) - 0.7) < 0.0001)
    }

    @Test func sentenceEndsAtItsPunctuation() {
        var builder = UtteranceBuilder()
        let finished = builder.add(tokens("Vamos começar agora. Quem fala", from: 0), listenedUntil: 2.6)
        #expect(finished.map(\.text) == ["Vamos começar agora."])
        #expect(finished.first?.end == 1.4)
        #expect(builder.openText == "Quem fala")
    }

    @Test func pauseEndsAnUtterance() {
        var builder = UtteranceBuilder()
        let early = builder.add(tokens("bom dia", from: 0), listenedUntil: 1.2)
        #expect(early.isEmpty)
        let finished = builder.add([], listenedUntil: 2)
        #expect(finished.map(\.text) == ["bom dia"])
        let later = builder.add(tokens("oi", from: 3) + tokens("tudo bem", from: 5), listenedUntil: 6)
        #expect(later.map(\.text) == ["oi"])
        let last = builder.flush()
        #expect(last?.text == "tudo bem")
        #expect(builder.flush() == nil)
    }

    @Test func endlessSpeechIsCut() {
        var builder = UtteranceBuilder()
        let text = Array(repeating: "palavra", count: 100).joined(separator: " ")
        let finished = builder.add(tokens(text, from: 0), listenedUntil: 50)
        #expect(finished.count == 2)
        #expect(finished.allSatisfy { $0.end - $0.start <= UtteranceBuilder.maximumLength })
    }

    @Test func languagesWithoutSpacesAreCutToo() {
        var builder = UtteranceBuilder()
        let characters = ["▁今", "日", "は", "会", "議", "。", "次", "の"].enumerated().map {
            RecognizedToken(text: $1, start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.3)
        }
        let finished = builder.add(characters, listenedUntil: 2.4)
        #expect(finished.map(\.text) == ["今日は会議。"])
        #expect(builder.openText == "次の")
    }
}

struct SpeakerTimelineTests {
    /// One row of eight probabilities per 10 ms.
    private func frames(_ speaker: Int?, seconds: Double) -> [Float] {
        var row = [Float](repeating: 0.1, count: 8)
        if let speaker { row[speaker] = 0.9 }
        return Array(repeating: row, count: Int(seconds * 100)).flatMap { $0 }
    }

    private func timeline(_ parts: [(Int?, Double)], origin: TimeInterval = 0) -> SpeakerTimeline {
        var timeline = SpeakerTimeline(origin: origin)
        for part in parts { timeline.append(probabilities: frames(part.0, seconds: part.1), speakers: 8) }
        return timeline
    }

    private func utterance(_ text: String, from start: TimeInterval) -> Utterance {
        Utterance(words: tokens(text, from: start).map {
            RecognizedWord(text: $0.text.replacing("▁", with: " "), start: $0.start, end: $0.end)
        })
    }

    @Test func joinsFramesIntoTurns() {
        let timeline = timeline([(0, 1), (0, 1), (nil, 0.5), (2, 1)], origin: 10)
        #expect(timeline.turns.map(\.speaker) == [0, 2])
        #expect(abs(timeline.end - 13.5) < 0.0001)
        #expect(timeline.speaker(from: 10.2, to: 11.8) == 0)
        #expect(timeline.speaker(from: 12.6, to: 13) == 2)
        #expect(timeline.speaker(from: 12.1, to: 12.15) == 0)
        #expect(timeline.speaker(from: 20, to: 21) == nil)
    }

    @Test func splitsAnUtteranceBetweenSpeakers() {
        let timeline = timeline([(0, 2), (1, 2)])
        let parts = timeline.split(utterance("a b c d e f g h", from: 0))
        #expect(parts.map(\.speaker) == [0, 1])
        #expect(parts.map(\.utterance.text) == ["a b c d", "e f g h"])
    }

    @Test func oneStrayWordStaysWithItsSentence() {
        let middle = timeline([(0, 2), (1, 0.5), (0, 2)]).split(utterance("a b c d e f g h", from: 0))
        #expect(middle.map(\.speaker) == [0])
        let first = timeline([(1, 0.5), (0, 4)]).split(utterance("a b c d e f", from: 0))
        #expect(first.map(\.speaker) == [0])
        #expect(first.first?.utterance.text == "a b c d e f")
    }

    @Test func unknownSpeakerKeepsTheText() {
        let parts = timeline([(nil, 5)]).split(utterance("a b c", from: 0))
        #expect(parts == [.init(speaker: nil, utterance: utterance("a b c", from: 0))])
    }

    @Test func forgetsOldTurns() {
        var timeline = timeline([(0, 1), (1, 1), (0, 1)])
        timeline.forget(before: 1.5)
        #expect(timeline.turns.map(\.speaker) == [1, 0])
        #expect(timeline.end == 3)
    }

    @Test func textWaitsForItsSpeakerButNotForever() {
        var queue = UtteranceQueue()
        let first = utterance("a b", from: 0), second = utterance("c d", from: 4)
        queue.add([first, second])
        #expect(queue.take(speakersKnownUntil: 0.5, listenedUntil: 3) == [])
        #expect(queue.take(speakersKnownUntil: 1, listenedUntil: 5) == [first])
        #expect(queue.waiting == [second])
        #expect(queue.take(speakersKnownUntil: 1, listenedUntil: 13) == [second])
    }
}

struct AppleResultMapperTests {
    @Test func timesCountFromTheMeeting() {
        var mapper = AppleResultMapper(source: .others)
        let event = mapper.event(text: " Olá. ", start: 1, end: 2, isFinal: true, origin: 30)
        #expect(event == TranscriptEvent(source: .others, text: "Olá.", start: 31, end: 32, isFinal: true))
    }

    @Test func emptyResultClearsAGuess() {
        var mapper = AppleResultMapper(source: .me)
        #expect(mapper.event(text: "", start: 0, end: 1, isFinal: true, origin: 0) == nil)
        _ = mapper.event(text: "hm", start: 0, end: 1, isFinal: false, origin: 0)
        let cleared = mapper.event(text: "", start: 0, end: 1, isFinal: true, origin: 0)
        #expect(cleared?.isFinal == false)
        #expect(mapper.event(text: "", start: 1, end: 2, isFinal: true, origin: 0) == nil)
    }

    @Test func invalidTimesDoNotEscape() {
        var mapper = AppleResultMapper(source: .me)
        let event = mapper.event(text: "a", start: .nan, end: .infinity, isFinal: false, origin: 5)
        #expect(event?.start == 5)
        #expect(event?.end == 5)
    }
}
