import Foundation
import NocthlyAudio
import NocthlyCore

// Prints how long the engines on this Mac take to turn a voice into text. Usage: nocthly-hear [apple|multilingual …]
// It reports and never fails: a virtual Mac may have no model, no voice, or never answer.

let limit: TimeInterval = 300
DispatchQueue.global().asyncAfter(deadline: .now() + limit) {
    print("Gave up after \(Int(limit)) s")
    exit(0)
}

let wanted = CommandLine.arguments.dropFirst().compactMap(TranscriptionEngineID.init(rawValue:))
let speeches = [
    (locale: "pt-BR", voice: "Luciana", text: """
        Bom dia, pessoal. O contrato novo começa em março e cobre as duas lojas. Falta decidir quem cuida do treinamento. \
        Eu posso mandar a proposta revisada até sexta-feira.
        """),
    (locale: "en-US", voice: "Samantha", text: """
        Good morning, everyone. The new contract starts in March and covers both stores. We still have to decide who runs \
        the training. I can send the revised proposal by Friday.
        """),
]
for engine in wanted.isEmpty ? [.apple] : wanted {
    for speech in speeches {
        print(await SpeechMeasure.line(on: engine, locale: speech.locale, voice: speech.voice, saying: speech.text))
    }
}
exit(0)
