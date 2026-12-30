import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMeetings

private func matcher(_ name: String, aliases: [String] = [], attendees: [String] = []) throws -> NameMatcher {
    try #require(NameMatcher(people: MeetingPeople(userName: name, aliases: aliases, attendees: attendees)))
}

struct NameMatcherTests {
    @Test(arguments: [
        "Ryan, você sabe quanto ficou a taxa de erro?", "Raian, você sabe quanto ficou a taxa de erro?",
        "raian você sabe quanto ficou a taxa de erro", "Rayan, tá aí?", "O que você acha, Rian?", "E aí Raiam, tudo certo?",
        "Ryan's the one who knows", "Rai an, você consegue ver isso?", "RYAN?",
    ])
    func findsRyanHoweverItWasHeard(_ text: String) throws {
        #expect(try !matcher("Ryan Costa").matches(in: text).isEmpty)
    }

    @Test(arguments: [
        "Raiane, você consegue revisar isso hoje?", "A Rayane vai mandar o relatório amanhã.", "Riane, pode falar.",
        "The rain delayed everything, you know?", "We ran the tests twice.", "Eles riam da situação.", "Brian, what do you think?",
        "Bryan can take it.", "O real está caindo.", "Juan, qual é o prazo?", "Ruan, qual é o prazo?", "", "...",
    ])
    func leavesOtherPeopleAndWordsAlone(_ text: String) throws {
        #expect(try matcher("Ryan Costa").matches(in: text).isEmpty)
    }

    @Test(arguments: [
        ("Thiago", "Tiago, manda pra gente?"), ("Matheus", "Mateus, você viu?"), ("Wesley", "Uesley, consegue?"),
        ("Guilherme", "Guilerme, como está?"), ("Kauã", "Cauã, qual o status?"), ("Nathália", "Natalia, e você?"),
        ("Henrique", "Enrique, alguma novidade?"), ("Jéssica", "Gessica, pode falar?"), ("Willian", "William, can you share?"),
        ("Michael", "Maicon, você vem?"), ("Jason", "Djeison, tá ouvindo?"), ("Stephanie", "Estefani, o que acha?"),
        ("Yasmin", "Iasmin, qual o próximo passo?"), ("Philipe", "Felipe, fechou?"), ("Catherine", "Katherine, any thoughts?"),
        ("João", "joao o que você acha"), ("Fernanda", "Fernamda, tem um minuto?"), ("Leonardo", "Leonarto, oi?"),
    ])
    func toleratesCommonRecognitionErrors(name: String, text: String) throws {
        #expect(try !matcher(name).matches(in: text).isEmpty)
    }

    @Test(arguments: [
        ("Daniel", "Daniela, você pode ver?"), ("Rafael", "Rafaela, o que acha?"), ("Paulo", "Paula, tudo bem?"),
        ("Mariana", "Marina, qual é o prazo?"), ("Marcelo", "Marcela, consegue?"), ("Carlos", "Os carros estão caros."),
        ("Leo", "Ele leu o documento."), ("Caio", "O servidor caiu ontem."), ("Eric", "Erica, can you take this?"),
        ("Ana", "Vou na reunião."), ("Bia", "Via de regra, sim."), ("Bia", "Baixa prioridade, eu acho."),
        ("Jason", "The API returns JSON, right?"), ("Marcos", "No macOS funciona."),
    ])
    func keepsSimilarNamesApart(name: String, text: String) throws {
        #expect(try matcher(name).matches(in: text).isEmpty)
    }

    @Test(arguments: [
        ("Mark", "Mark, can you share your screen?", true), ("Mark", "So Mark will take that one.", true),
        ("Mark", "Let's mark the date.", false), ("Mark", "Mark the date, please.", false), ("Mark", "what do you think, mark?", true),
        ("Will", "Will, what's the status?", true), ("Will", "Will you send it?", false), ("Will", "We will send it.", false),
        ("Clara", "Clara, o que você acha?", true), ("Clara", "A resposta ficou clara.", false), ("Clara", "clara qual é o prazo", true),
        ("Vitória", "Foi uma vitória do time.", false), ("Vitória", "E aí, Vitória, como ficou?", true),
        ("Rosa", "O botão rosa não aparece.", false), ("Caio", "Acho que o Caio sabe.", true),
    ])
    func ordinaryWordsNeedSignsOfBeingAName(name: String, text: String, isFound: Bool) throws {
        #expect(try !matcher(name).matches(in: text).isEmpty == isFound)
    }

    @Test func aliasesAndCompoundNames() throws {
        let ana = try matcher("Ana Paula Souza", aliases: ["Aninha", "AP"])
        #expect(ana.matches(in: "Anapaula, você vem?").first?.heard == "Anapaula")
        #expect(ana.matches(in: "Fala, Ana Paula!").first?.heard == "Ana Paula")
        #expect(!ana.matches(in: "Oi, Aninha, tudo bem?").isEmpty)
        #expect(!ana.matches(in: "AP, qual o status?").isEmpty)
        #expect(ana.matches(in: "O Souza ligou.").isEmpty)
    }

    @Test func anotherPersonInTheMeetingIsNotTheUser() throws {
        // "Rian" sounds like Ryan, but Rian was invited.
        #expect(try matcher("Ryan", attendees: ["Rian Alves", "Ryan Costa"]).matches(in: "Rian, pode falar?").isEmpty)
        #expect(try !matcher("Ryan", attendees: ["Rian Alves", "Ryan Costa"]).matches(in: "Ryan, pode falar?").isEmpty)
    }

    @Test func noNameNoMatcher() {
        #expect(NameMatcher(people: MeetingPeople(userName: "  ")) == nil)
        #expect(NameMatcher(people: MeetingPeople(userName: "", aliases: ["Rai"])) != nil)
        #expect(MentionDetector(people: MeetingPeople(userName: "")) == nil)
    }
}

struct CallHeuristicTests {
    @Test(arguments: [
        ("Beleza, então o beta sai na quinta. Raian, você sabe quanto ficou a taxa de erro na última semana? Acho que subiu.",
         "Raian, você sabe quanto ficou a taxa de erro na última semana?"),
        ("Ryan? O que você acha do prazo?", "Ryan? O que você acha do prazo?"),
        ("O que você acha disso, Ryan?", "O que você acha disso, Ryan?"),
        ("What do you think Ryan?", "What do you think Ryan?"),
        ("E o Ryan? Tá ouvindo a gente?", "E o Ryan? Tá ouvindo a gente?"),
        ("raian você consegue mandar os números até amanhã", "raian você consegue mandar os números até amanhã"),
        ("Okay Ryan, walk us through the rollout plan.", "Okay Ryan, walk us through the rollout plan."),
        ("So, Ryan, any update on the migration", "So, Ryan, any update on the migration"),
        ("Oi Ryan, uma pergunta. Quando sai a próxima versão?", "Oi Ryan, uma pergunta. Quando sai a próxima versão?"),
        ("Ryan, are you there?", "Ryan, are you there?"),
    ])
    func findsTheQuestion(text: String, question: String) throws {
        #expect(CallHeuristic.question(in: text, names: try matcher("Ryan")) == question)
    }

    @Test(arguments: [
        "O Ryan vai mandar os números amanhã.", "Alguém sabe se o Ryan já chegou?", "Vou falar com o Ryan, tudo bem?",
        "Did Ryan send the report?", "I talked to Ryan about it, okay?", "Obrigado, Ryan. Alguma dúvida, pessoal?",
        "Thanks Ryan. Any questions from the others?", "Ryan mandou o relatório. Alguém leu?", "Ryan's team shipped it, right?",
        "Ryan, valeu. Marina, o que você acha?", "Raiane, você consegue revisar isso hoje?", "O que você acha, Marina?",
        "Ryan, perfeito.",
    ])
    func talkingAboutTheUserIsNotACall(_ text: String) throws {
        #expect(CallHeuristic.question(in: text, names: try matcher("Ryan")) == nil)
    }
}
