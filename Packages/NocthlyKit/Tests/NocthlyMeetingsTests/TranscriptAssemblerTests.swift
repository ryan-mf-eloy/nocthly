import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private func final(_ source: AudioSource, _ text: String, _ start: Double, _ end: Double, speaker: String? = nil) -> TranscriptEvent {
    TranscriptEvent(source: source, speaker: speaker, text: text, start: start, end: end, isFinal: true)
}

private func volatile(_ source: AudioSource, _ text: String, _ start: Double, _ end: Double) -> TranscriptEvent {
    TranscriptEvent(source: source, text: text, start: start, end: end, isFinal: false)
}

struct TranscriptAssemblerTests {
    @Test func volatileTextIsReplacedAndThenBecomesFinal() {
        var transcript = TranscriptAssembler()
        transcript.apply(volatile(.others, "Vamos passar", 0, 1))
        transcript.apply(volatile(.others, "Vamos passar pelo que falta", 0, 2))
        #expect(transcript.volatile[.others] == "Vamos passar pelo que falta")
        #expect(transcript.segments.isEmpty)

        transcript.apply(final(.others, "Vamos passar pelo que falta para quinta.", 0, 3))
        #expect(transcript.volatile[.others] == nil)
        #expect(transcript.segments.map(\.text) == ["Vamos passar pelo que falta para quinta."])
    }

    /// Where it is shown while it may change is where it stays.
    @Test func openTextKnowsTheParagraphItGoesOn() {
        var transcript = TranscriptAssembler()
        transcript.apply(volatile(.others, "O beta", 0, 1))
        #expect(transcript.continued.isEmpty)
        transcript.apply(final(.others, "O beta está pronto.", 0, 2))
        let paragraph = transcript.segments[0].id
        transcript.apply(volatile(.others, "falta o vídeo", 2.5, 3))
        transcript.apply(volatile(.me, "eu gravo", 3, 4))
        #expect(transcript.continued == [.others: paragraph])
        transcript.apply(final(.others, "Falta o vídeo.", 2.5, 4))
        #expect(transcript.segments.map(\.id) == [paragraph] && transcript.continued.isEmpty)
        // After a pause it begins another one.
        transcript.apply(volatile(.others, "Bom", 9, 10))
        #expect(transcript.continued.isEmpty)
    }

    @Test func aFinalOnlyClearsItsOwnSource() {
        var transcript = TranscriptAssembler()
        transcript.apply(volatile(.me, "Eu acho", 1, 2))
        transcript.apply(final(.others, "O vídeo ainda não foi gravado.", 0, 2))
        #expect(transcript.volatile == [.me: "Eu acho"])
    }

    @Test func shortSegmentsOfOneSpeakerBecomeAParagraph() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "O beta está pronto,", 0, 2, speaker: "Marina"))
        transcript.apply(final(.others, "falta só o vídeo.", 2.4, 4, speaker: "Marina"))
        let id = transcript.segments[0].id
        transcript.apply(final(.others, "Quem grava?", 5, 6, speaker: "Marina"))
        #expect(transcript.segments.map(\.text) == ["O beta está pronto, falta só o vídeo. Quem grava?"])
        #expect(transcript.segments[0].id == id)
        #expect(transcript.segments[0].start == 0)
        #expect(transcript.segments[0].end == 6)
    }

    @Test func paragraphsBreakOnSpeakerPauseAndLength() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "Um.", 0, 1, speaker: "Marina"))
        transcript.apply(final(.others, "Dois.", 1.2, 2, speaker: "Theo"))
        transcript.apply(final(.me, "Três.", 2.2, 3))
        transcript.apply(final(.others, "Quatro.", 3.2, 4, speaker: "Theo"))
        transcript.apply(final(.others, "Cinco, depois de uma pausa.", 9, 10, speaker: "Theo"))
        #expect(transcript.segments.map(\.text) == ["Um.", "Dois.", "Três.", "Quatro.", "Cinco, depois de uma pausa."])

        var monologue = TranscriptAssembler()
        let sentence = "Esta é uma frase de tamanho comum em uma reunião de acompanhamento do projeto."
        for index in 0..<20 { monologue.apply(final(.others, sentence, Double(index) * 4, Double(index) * 4 + 3.5)) }
        #expect(monologue.segments.count > 3)
        #expect(monologue.segments.allSatisfy { $0.text.count <= 520 && $0.text.hasSuffix(".") })
    }

    @Test func lateResultsAreOrderedByTime() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.me, "Gravo hoje à tarde.", 12, 14))
        transcript.apply(final(.others, "O vídeo ainda não foi gravado, certo?", 6, 11))
        #expect(transcript.segments.map(\.source) == [.others, .me])
    }

    // MARK: Echo

    @Test(arguments: [true, false])
    func theMicrophoneHearingTheSpeakersIsDropped(othersFirst: Bool) {
        var transcript = TranscriptAssembler()
        let others = final(.others, "Então o único risco é a taxa de erro do beta.", 10, 14)
        // The echo is recognised with small mistakes.
        let echo = final(.me, "então o único risco e a taxa de erros do beta", 10.6, 14.5)
        for event in othersFirst ? [others, echo] : [echo, others] { transcript.apply(event) }
        #expect(transcript.segments.map(\.source) == [.others])
        #expect(transcript.segments[0].text == "Então o único risco é a taxa de erro do beta.")
    }

    @Test func anEchoSplitDifferentlyIsStillAnEcho() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "We should ship on Thursday because the beta numbers look good.", 10, 15))
        transcript.apply(final(.me, "ship on Thursday because the beta", 11, 13))
        #expect(transcript.segments.map(\.source) == [.others])
    }

    @Test func realAnswersAreNotEchoes() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "Você consegue mandar o relatório hoje, sim ou não?", 10, 13))
        transcript.apply(final(.me, "Sim.", 13.4, 14))
        transcript.apply(final(.me, "Mando o relatório até as seis da tarde.", 20, 23))
        #expect(transcript.segments.map(\.source) == [.others, .me, .me])
    }

    @Test func theSameWordsMuchLaterAreNotAnEcho() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "Vamos lançar o beta na quinta-feira.", 10, 13))
        transcript.apply(final(.me, "Vamos lançar o beta na quinta-feira.", 16, 19))
        #expect(transcript.segments.count == 2)
    }

    @Test func aVolatileEchoIsHidden() {
        var transcript = TranscriptAssembler()
        transcript.apply(volatile(.others, "a gente precisa fechar o escopo hoje", 5, 8))
        transcript.apply(volatile(.me, "a gente precisa fechar o escopo", 5.3, 7.8))
        #expect(transcript.volatile[.me] == nil)
        transcript.apply(volatile(.me, "tenho uma dúvida sobre isso", 7, 8))
        #expect(transcript.volatile[.me] == "tenho uma dúvida sobre isso")
    }

    // MARK: Settling

    @Test func settledParagraphsNeverChange() {
        var transcript = TranscriptAssembler()
        var seen: [UUID: TranscriptSegment] = [:]
        for index in 0..<60 {
            let start = Double(index) * 3
            let isMe = index % 7 == 0
            // Different sentences: similar ones this close would be an echo.
            let text = isMe ? "Eu respondo a pergunta \(index) com outras palavras." : "Os outros falam do assunto \(index) aqui."
            transcript.apply(volatile(isMe ? .me : .others, "fala \(index)", start, start + 1))
            transcript.apply(final(isMe ? .me : .others, text, start, start + 2.5))
            for segment in transcript.settled {
                if let before = seen[segment.id] { #expect(before == segment) }
                seen[segment.id] = segment
            }
        }
        #expect(transcript.settled.count > 5)
        transcript.finish()
        #expect(transcript.settled.count == transcript.segments.count)
        #expect(transcript.open.isEmpty)
        #expect((0..<60).allSatisfy { index in transcript.segments.contains { $0.text.contains(" \(index) ") } })
    }

    @Test func speechStillBeingRecognisedHoldsParagraphsBack() {
        var transcript = TranscriptAssembler()
        transcript.apply(volatile(.others, "o que a gente", 1, 2))
        transcript.apply(final(.me, "Uma frase minha.", 2, 4))
        transcript.apply(final(.me, "Outra, bem depois.", 30, 32))
        // The others may still turn out to have said the same thing at 2 s.
        #expect(transcript.settled.isEmpty)
        transcript.apply(final(.others, "O que a gente decide hoje?", 1, 3))
        #expect(transcript.settled.count == 2)
    }

    @Test func finishingKeepsTheWordsInTheAir() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "Então ficamos assim.", 0, 2))
        transcript.apply(volatile(.others, "obrigado pessoal até", 6, 8))
        transcript.finish()
        #expect(transcript.settled.map(\.text) == ["Então ficamos assim.", "obrigado pessoal até"])
        #expect(transcript.volatile.isEmpty)
    }

    @Test func brokenTimesAndBlankTextDoNoHarm() {
        var transcript = TranscriptAssembler()
        transcript.apply(final(.others, "Oi.", .nan, .infinity))
        transcript.apply(final(.others, "   ", 1, 2))
        transcript.apply(final(.me, "Tudo bem por aqui?", -4, -8))
        #expect(transcript.segments.count == 2)
        #expect(transcript.segments.allSatisfy { $0.start >= 0 && $0.end >= $0.start })
    }
}

struct TranscriptFormatterTests {
    @Test func timestamps() {
        #expect(TranscriptFormatter.timestamp(0) == "00:00")
        #expect(TranscriptFormatter.timestamp(754.9) == "12:34")
        #expect(TranscriptFormatter.timestamp(3754) == "1:02:34")
        #expect(TranscriptFormatter.timestamp(.nan) == "00:00")
        #expect(TranscriptFormatter.seconds(from: "[12:34]") == 754)
        #expect(TranscriptFormatter.seconds(from: "1:02:34") == 3754)
        #expect(TranscriptFormatter.seconds(from: "90") == 90)
        #expect(TranscriptFormatter.seconds(from: "soon") == nil)
    }

    @Test func chunksKeepEveryParagraphInOrder() {
        let segments = (0..<50).map {
            TranscriptSegment(source: .others, text: String(repeating: "palavra ", count: 10) + "\($0)", start: Double($0), end: Double($0) + 1)
        }
        let chunks = TranscriptFormatter.chunks(segments, limit: 600, people: MeetingPeople(userName: "Ryan"))
        #expect(chunks.count > 5)
        #expect(chunks.flatMap { $0 } == segments)
    }
}
