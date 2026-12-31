import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private extension MeetingController {
    var expected: [String]? { current?.terms.map(\.term) }
}

struct GlossaryCorrectorTests {
    private static let terms = [
        GlossaryTerm(term: "OKR", sounds: ["oquei erre", "okay are", "ok r"]),
        GlossaryTerm(term: "Nocthly", sounds: ["noctly", "noc li"]),
        GlossaryTerm(term: "Orion", sounds: ["orião"]),
        GlossaryTerm(term: "Nocthly Pro", sounds: ["pro"]),
        GlossaryTerm(term: "Ação Rápida", sounds: ["assão rápida"]),
    ]
    private let corrector = GlossaryCorrector(Self.terms)

    @Test(arguments: [
        ("O oquei erre do trimestre mudou.", "O OKR do trimestre mudou."),
        ("OQUEI ERRE? Oquei-erre, então.", "OKR? OKR, então."),
        // Accents and capitals do not matter.
        ("Quem cuida do Oriao, e do ORIÃO?", "Quem cuida do Orion, e do Orion?"),
        ("A assao rapida abriu", "A Ação Rápida abriu"),
        ("Abre o noc li e o noctly.", "Abre o Nocthly e o Nocthly."),
        ("noctly", "Nocthly"),
    ])
    func whatWasHeardBecomesTheTermInPortuguese(heard: String, written: String) {
        #expect(corrector.correct(heard) == written)
    }

    @Test(arguments: [
        ("Our okay are for this quarter is late.", "Our OKR for this quarter is late."),
        ("Open Noctly and look at the OK R.", "Open Nocthly and look at the OKR."),
        ("It's the noctly's roadmap", "It's the Nocthly's roadmap"),
    ])
    func whatWasHeardBecomesTheTermInEnglish(heard: String, written: String) {
        #expect(corrector.correct(heard) == written)
    }

    @Test(arguments: [
        // Never inside another word.
        "O professor promoveu o projeto", "Constelação de orions e noctlys", "The improvement is okay area by area",
        // Never across a pause.
        "Oquei. Erre o quanto quiser", "Tudo ok, R", "É oquei\nerre",
        // What is already right, also when a sound is part of it.
        "O Nocthly Pro saiu", "o nocthly pro", "OKR e okr",
        // Everything else stays as it was said, with its spaces.
        "Ah,  é…  então tá — 0,8% ok?", "", "   ",
    ])
    func nothingElseChanges(text: String) {
        #expect(corrector.correct(text) == text)
    }

    @Test func theLongestSoundWins() {
        let corrector = GlossaryCorrector([GlossaryTerm(term: "CRM", sounds: ["ce erre"]), GlossaryTerm(term: "CRM Vendas", sounds: ["ce erre vendas"])])
        #expect(corrector.correct("o ce erre vendas e o ce erre") == "o CRM Vendas e o CRM")
    }

    @Test func theTermOfTheProjectWins() {
        let everywhere = GlossaryTerm(term: "Ária", sounds: ["aria"]), project = GlossaryTerm(term: "ARIA", sounds: ["aria"], projectID: UUID())
        #expect(GlossaryCorrector([everywhere, project]).correct("a aria caiu") == "a ARIA caiu")
        #expect(GlossaryCorrector([everywhere]).correct("a aria caiu") == "a Ária caiu")
    }

    /// "ia" is a verb and "IA" is not, so the capitals only change when the person says so.
    @Test func capitalsOnlyChangeWhenAskedTo() {
        #expect(GlossaryCorrector([GlossaryTerm(term: "IA")]).correct("ele ia usar ia") == "ele ia usar ia")
        #expect(GlossaryCorrector([GlossaryTerm(term: "OKR", sounds: ["okr"])]).correct("o okr e o Okr") == "o OKR e o OKR")
    }

    @Test func anEmptyGlossaryOrAnEmptyTermDoesNothing() {
        #expect(GlossaryCorrector().correct("oquei erre") == "oquei erre")
        #expect(GlossaryCorrector([GlossaryTerm(term: " ", sounds: ["oquei erre"]), GlossaryTerm(term: "OKR", sounds: ["", "?!"])]).correct("oquei erre?!") == "oquei erre?!")
    }
}

struct MeetingGlossaryTests {
    @Test func theTextIsCorrectedBeforeItIsKept() async throws {
        let studio = Studio(glossary: FakeGlossary([GlossaryTerm(term: "Orion", sounds: ["orião"])]))
        let id = try await studio.begin()
        #expect(studio.transcriber.requests.first?.vocabulary.contains("Orion") == true)
        studio.transcriber.guess(.others, "O orião", at: 0)
        await studio.eventuallyLive("the volatile text") { $0.volatile[.others] == "O Orion" }
        studio.transcriber.say(.others, "O orião atrasou.", at: 0)
        await studio.eventuallyLive("the sentence") { $0.record.segments.map(\.text) == ["O Orion atrasou."] }
        await studio.control.stop()
        #expect(studio.meetings[id]?.segments.map(\.text) == ["O Orion atrasou."])
        await studio.eventuallyGone()
    }

    @Test func aTermAddedInTheMiddleIsUsedFromThenOn() async throws {
        let glossary = FakeGlossary([])
        let studio = Studio(glossary: glossary)
        try await studio.begin()
        await studio.say(.others, "O orião atrasou.", at: 0)
        try await glossary.save(GlossaryTerm(term: "Orion", sounds: ["orião"]))
        await eventually("the new term") { await studio.control.expected == ["Orion"] }
        await studio.say(.me, "Quem cuida do Orion?", at: 20)
        studio.transcriber.say(.others, "O orião é da Marina.", at: 40)
        await studio.eventuallyLive("the sentence") { $0.record.segments.map(\.text) == ["O orião atrasou.", "Quem cuida do Orion?", "O Orion é da Marina."] }
        await studio.control.stop()
        await studio.eventuallyGone()
    }

    @Test func eachProjectHasItsOwnTerms() async throws {
        let project = UUID()
        let studio = Studio(glossary: FakeGlossary([GlossaryTerm(term: "Orion", sounds: ["orião"], projectID: project), GlossaryTerm(term: "OKR")]))
        try await studio.begin()
        let vocabulary = try #require(studio.transcriber.requests.first?.vocabulary)
        #expect(vocabulary.contains("OKR") && !vocabulary.contains("Orion"))
        await studio.control.setProject(project)
        #expect(await studio.control.expected == ["Orion", "OKR"])
        studio.transcriber.say(.others, "O orião atrasou.", at: 0)
        await studio.eventuallyLive("the sentence") { $0.record.segments.map(\.text) == ["O Orion atrasou."] }
        await studio.control.stop()
        await studio.eventuallyGone()
    }
}
