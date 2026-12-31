import Foundation
import NocthlyCore
import Testing

struct SpeechPhrasesTests {
    @Test func aGuessIsReplacedAndThenStays() {
        var phrases = SpeechPhrases()
        #expect(phrases.take("bom", from: 0, to: 0.5, isFinal: false, settledUntil: 0)?.open?.text == "bom")
        #expect(phrases.take("bom dia", from: 0, to: 1, isFinal: false, settledUntil: 0)?.open?.text == "bom dia")
        #expect(phrases.take("bom dia", from: 0, to: 1, isFinal: false, settledUntil: 0) == nil)
        let last = phrases.take(" Bom dia. ", from: 0, to: 1, isFinal: true, settledUntil: 1)
        #expect(last?.settled == [.init(text: "Bom dia.", start: 0, end: 1)])
        #expect(last?.open == nil)
    }

    @Test func aGuessThatWasRightStaysWithoutComingAgain() {
        var phrases = SpeechPhrases()
        _ = phrases.take("Vamos lançar na quinta.", from: 0, to: 2, isFinal: false, settledUntil: 0)
        let next = phrases.take("Depois", from: 3, to: 3.5, isFinal: false, settledUntil: 2.4)
        #expect(next?.settled.map(\.text) == ["Vamos lançar na quinta."])
        #expect(next?.open?.text == "Depois")
    }

    @Test func aSettledPartLeavesTheRestOpen() {
        var phrases = SpeechPhrases()
        _ = phrases.take("um", from: 0, to: 1, isFinal: false, settledUntil: 0)
        #expect(phrases.take("dois", from: 1, to: 2, isFinal: false, settledUntil: 0)?.open?.text == "um dois")
        let change = phrases.take("Um", from: 0, to: 1, isFinal: true, settledUntil: 1)
        #expect(change?.settled.map(\.text) == ["Um"])
        #expect(change?.open == .init(text: "dois", start: 1, end: 2))
    }

    @Test func quietSettlesAndALateFinalDoesNotRepeatIt() {
        var phrases = SpeechPhrases()
        _ = phrases.take("sim", from: 4, to: 4.6, isFinal: false, settledUntil: 0)
        #expect(phrases.settle(until: 5.4)?.settled.map(\.text) == ["sim"])
        #expect(phrases.take("Sim.", from: 4, to: 4.6, isFinal: true, settledUntil: 5.4) == nil)
        #expect(phrases.settleAll() == nil)
    }

    @Test func noiseTakenForAWordGoesAway() {
        var phrases = SpeechPhrases()
        #expect(phrases.take("", from: 0, to: 1, isFinal: true, settledUntil: 1) == nil)
        _ = phrases.take("hm", from: 1, to: 2, isFinal: false, settledUntil: 1)
        let change = phrases.take("", from: 1, to: 2, isFinal: true, settledUntil: 2)
        #expect(change?.settled == [] && change?.open == nil)
    }

    @Test func invalidTimesDoNotEscape() {
        var phrases = SpeechPhrases()
        let phrase = phrases.take("a", from: .nan, to: .infinity, isFinal: false, settledUntil: .nan)?.open
        #expect(phrase == .init(text: "a", start: 0, end: 0))
        #expect(phrases.take("b", from: .nan, to: .nan, isFinal: true, settledUntil: .nan)?.settled.map(\.text) == ["b"])
        #expect(phrases.take("c", from: .nan, to: .nan, isFinal: true, settledUntil: .nan)?.settled.map(\.text) == ["c"])
    }
}

struct SpokenTextTests {
    private func event(_ text: String, isFinal: Bool) -> TranscriptEvent {
        TranscriptEvent(source: .me, text: text, start: 0, end: 1, isFinal: isFinal)
    }

    @Test func guessesReplaceOneAnotherAndFinalTextAddsUp() {
        var text = SpokenText()
        text.hear(event("oi", isFinal: false))
        text.hear(event("oi tudo", isFinal: false))
        #expect(text.settled.isEmpty && text.volatile == "oi tudo")
        text.hear(event("Oi, tudo bem?", isFinal: true))
        text.hear(event(" e com", isFinal: false))
        #expect(text.settled == "Oi, tudo bem?" && text.volatile == "e com")
        text.settle()
        #expect(text.settled == "Oi, tudo bem? e com" && text.volatile.isEmpty)
    }
}

struct SpeechPausesTests {
    /// Chunks of a tenth of a second at one loudness.
    private func hear(_ amplitude: Float, for seconds: Double, from start: inout Double, _ pauses: inout SpeechPauses) -> [Double] {
        (0..<Int(seconds * 10)).compactMap { _ in
            let chunk = AudioChunk(samples: [Float](repeating: amplitude, count: 1_600), start: start)
            start = chunk.end
            return pauses.hear(chunk) ? chunk.end : nil
        }
    }

    @Test func quietAfterSpeechIsNoticedOnce() {
        var pauses = SpeechPauses(), time = 0.0
        #expect(hear(0, for: 3, from: &time, &pauses).isEmpty)
        #expect(hear(0.1, for: 2, from: &time, &pauses).isEmpty)
        #expect(hear(0, for: 0.4, from: &time, &pauses).isEmpty)
        #expect(hear(0.1, for: 1, from: &time, &pauses).isEmpty)
        #expect(pauses.isSpeaking)
        let noticed = hear(0, for: 10, from: &time, &pauses)
        #expect(noticed.count == 1)
        #expect(noticed.allSatisfy { $0 > 7.1 && $0 < 7.4 })
        #expect(!pauses.isSpeaking)
    }

    @Test func steadyNoiseIsNotSpeech() {
        var pauses = SpeechPauses(), time = 0.0
        _ = hear(0.01, for: 90, from: &time, &pauses)
        _ = hear(0.1, for: 2, from: &time, &pauses)
        #expect(hear(0.01, for: 2, from: &time, &pauses).count == 1)
    }
}

struct SpeechTapeTests {
    private func chunk(_ index: Int) -> AudioChunk { AudioChunk(samples: [Float](repeating: Float(index), count: 1_600), start: Double(index) / 10) }

    @Test func whoeverTakesOverHearsWhatWasNotConfirmed() async {
        let tape = SpeechTape()
        for index in 0..<5 { tape.add(chunk(index)) }
        var first = tape.play().makeAsyncIterator()
        #expect(await first.next() == chunk(0))
        tape.confirm(until: 0.31)
        tape.confirm(until: 0.1)
        let second = tape.play()
        tape.add(chunk(5))
        tape.end()
        var heard: [AudioChunk] = []
        for await chunk in second { heard.append(chunk) }
        #expect(heard == [chunk(3), chunk(4), chunk(5)])
        #expect(tape.confirmed == 0.31)
        var third = tape.play().makeAsyncIterator()
        #expect(await third.next() == chunk(3))
    }

    @Test func aListenerThatIsCancelledDoesNotEndTheOthers() async {
        let tape = SpeechTape()
        let stream = tape.play()
        let task = Task { for await _ in stream {} }
        task.cancel()
        await task.value
        tape.add(chunk(0))
        var next = tape.play().makeAsyncIterator()
        #expect(await next.next() == chunk(0))
    }

    @Test func keepsTheLastMinute() async {
        let tape = SpeechTape()
        for index in 0..<900 { tape.add(chunk(index)) }
        tape.end()
        var heard: [AudioChunk] = []
        for await chunk in tape.play() { heard.append(chunk) }
        #expect(heard.last == chunk(899))
        #expect(abs(Double(heard.count) - 600) <= 1)
    }
}

struct DictationTextTests {
    private func said(_ settled: String, _ volatile: String = "", in field: String, at caret: Int? = nil) -> DictationText {
        var text = DictationText(field: field, caret: caret)
        text.hear(settled: settled, volatile: volatile)
        return text
    }

    @Test func wordsGoToTheCaretWithTheirSpaces() {
        #expect(said("Bom dia.", in: "").text == "Bom dia.")
        #expect(said("amanhã", in: "Revise isto").text == "Revise isto amanhã")
        #expect(said("amanhã", in: "Revise isto ").text == "Revise isto amanhã")
        #expect(said("isto", in: "Revise amanhã", at: 7).text == "Revise isto amanhã")
        #expect(said("isto", in: "Revise, por favor", at: 6).text == "Revise isto, por favor")
        #expect(said("depois", in: "antes\n").text == "antes\ndepois")
        #expect(said("isto", in: "Revise", at: 99).text == "Revise isto")
    }

    @Test func whatMayStillChangeIsToldApart() {
        let text = said("Já foi.", "ainda não", in: "🙂 olá", at: 2)
        #expect(text.text == "🙂 Já foi. ainda não olá")
        let marked = text.volatileRange.flatMap { Range($0, in: text.text) }.map { String(text.text[$0]) }
        #expect(marked == "ainda não")
        #expect(text.caret == "🙂 Já foi. ainda não".utf16.count)
        #expect(said("Já foi.", in: "").volatileRange == nil)
    }

    @Test func nothingSaidChangesNothing() {
        let text = said("", " ", in: "Revise isto", at: 6)
        #expect(text.isEmpty)
        #expect(text.text == "Revise isto")
        #expect(text.original == "Revise isto")
        #expect(said("algo", in: "Revise isto").original == "Revise isto")
    }

    @Test func aForgottenMicrophoneCloses() {
        var patience = DictationPatience()
        // The language is still being downloaded.
        #expect(!patience.isOver(at: 500))
        patience.hear(at: 0, isText: false)
        #expect(!patience.isOver(at: 11))
        #expect(patience.isOver(at: 12))
        patience.hear(at: 5, isText: true)
        #expect(!patience.isOver(at: 10))
        patience.hear(at: 9, isText: false)
        #expect(!patience.isOver(at: 14))
        #expect(patience.isOver(at: 15))
    }
}
