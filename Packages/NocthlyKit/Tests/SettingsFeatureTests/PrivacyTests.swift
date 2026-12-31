import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

@MainActor
@Suite("Hiding")
struct StealthTests {
    @Test func theResultsUseTheAgreedWords() {
        inLanguage(.portuguese) {
            #expect(StealthPresentation(.hidden).title == "Oculto nas capturas modernas")
            #expect(StealthPresentation(.notGuaranteed).title == "Este macOS mostra o Nocthly")
            #expect(StealthPresentation(.inconclusive(reason: "Sem permissão")).title == "Não foi possível verificar")
            #expect(StealthPresentation(.inconclusive(reason: "Sem permissão")).message == "Sem permissão")
            #expect(StealthPresentation.caveat.contains("APIs antigas"))
            #expect(StealthPresentation.caveat.contains("laranja"))
        }
    }

    @Test func testsByItselfOnlyWhenItCanAndThereIsNoResult() async {
        let system = FakeSystem()
        let settings = SettingsStore(fileURL: nil)
        await StealthModel(system: system, settings: settings, settling: .zero).load(canCapture: false)
        #expect(system.probes == 0)
        let model = StealthModel(system: system, settings: settings, settling: .zero)
        await model.load(canCapture: true)
        #expect(system.probes == 1)
        #expect(model.status == .hidden && model.didRun)

        system.stealthStatus = .notGuaranteed
        await StealthModel(system: system, settings: settings, settling: .zero).load(canCapture: true)
        #expect(system.probes == 1)
    }

    @Test func doesNotTestWhatIsTurnedOff() async {
        let system = FakeSystem()
        let settings = SettingsStore(fileURL: nil)
        settings.settings.privacy.hidesFromCapture = false
        await StealthModel(system: system, settings: settings, settling: .zero).load(canCapture: true)
        #expect(system.probes == 0)
    }

    /// The page that started it went away with its tasks.
    @Test func leavingThePageDoesNotLoseTheResult() async {
        let system = FakeSystem()
        let model = StealthModel(system: system, settings: SettingsStore(fileURL: nil), settling: .zero)
        let page = Task { await model.load(canCapture: true) }
        page.cancel()
        await page.value
        #expect(model.status == .hidden && !model.isRunning)
    }

    @Test func turningItOnTestsAndTurningItOffDoesNot() async {
        let system = FakeSystem()
        let settings = SettingsStore(fileURL: nil)
        let model = StealthModel(system: system, settings: settings, settling: .zero)
        await model.setHidden(false)
        #expect(model.status == .off && system.probes == 0)
        #expect(!settings.settings.privacy.hidesFromCapture)
        await model.setHidden(true)
        #expect(model.status == .hidden && system.probes == 1)
        #expect(settings.settings.privacy.hidesFromCapture)
    }
}

@MainActor
@Suite("Erasing")
struct ErasureTests {
    private let count = StoredDataCount(conversations: 12, meetings: 1, notes: 34, captures: 0, connections: 3)

    @Test func theQuestionSaysHowMany() {
        inLanguage(.portuguese) {
            #expect(ErasureText.question(.conversations, count) == "Apagar 12 conversas?")
            #expect(ErasureText.question(.meetings, count) == "Apagar 1 reunião?")
            #expect(ErasureText.question(.everything, count) == "Apagar tudo?")
        }
        inLanguage(.english) {
            #expect(ErasureText.question(.notes, count) == "Erase 34 notes?")
            #expect(ErasureText.question(.meetings, count) == "Erase 1 meeting?")
        }
    }

    @Test func everythingListsWhatGoesAndWhatStays() {
        inLanguage(.english) {
            let text = ErasureText.consequence(.everything, count, isMirrored: false)
            #expect(text.contains("12 conversations, 1 meeting, 34 notes, and 3 connections"))
            #expect(!text.contains("capture in the history") && !text.contains("0 "))
            #expect(text.contains("your AI and transcription keys"))
            #expect(text.hasSuffix("This cannot be undone."))
        }
    }

    @Test func whatTheAssistantKnowsHasItsOwnWords() {
        let count = StoredDataCount(notes: 34, terms: 1, memories: 5, knowledge: 2)
        inLanguage(.portuguese) {
            #expect(ErasureText.question(.personal, count) == "Apagar o que o assistente sabe?")
            #expect(ErasureText.amount(.personal, count) == "8 itens")
            let text = ErasureText.consequence(.personal, count, isMirrored: true)
            #expect(text.contains("2 fontes de conhecimento, 1 jargão e 5 memórias"))
            // The notes are not part of it, and the files of the person never are.
            #expect(!text.contains("34") && !text.contains("Markdown") && text.contains("Seus arquivos"))
        }
        inLanguage(.english) {
            #expect(ErasureText.consequence(.everything, count, isMirrored: false).contains("2 knowledge sources, 1 glossary term, and 5 memories"))
        }
    }

    /// A command-line app keeps the conversations it answered in a folder of its own, out of reach.
    @Test(arguments: [DataScope.conversations, .everything])
    func doesNotSayThatConversationsLeaveTheMac(_ scope: DataScope) {
        inLanguage(.portuguese) {
            let text = ErasureText.consequence(scope, count, isMirrored: false)
            #expect(text.contains("programa como o claude") || text.contains("programas como o claude"))
            #expect(!text.contains("deste Mac"))
        }
        inLanguage(.english) {
            let text = ErasureText.consequence(scope, count, isMirrored: false)
            #expect(text.contains("such as claude"))
            #expect(!text.contains("this Mac"))
        }
    }

    @Test func warnsAboutTheMirroredFilesOnlyWhenTheyGo() {
        inLanguage(.portuguese) {
            #expect(ErasureText.consequence(.notes, count, isMirrored: true).contains("Markdown"))
            #expect(!ErasureText.consequence(.notes, count, isMirrored: false).contains("Markdown"))
            #expect(!ErasureText.consequence(.meetings, count, isMirrored: true).contains("Markdown"))
            #expect(!ErasureText.consequence(.everything, StoredDataCount(), isMirrored: true).contains("Markdown"))
        }
    }

    @Test func countsAgainAfterErasing() async {
        let model = ErasureModel(eraser: FakeEraser(count))
        await model.load()
        #expect(await model.erase(.notes))
        #expect(model.count?.notes == 0)
        #expect(model.count?.conversations == 12)
        #expect(model.problem == nil)
    }

    @Test func explainsWhenNotEverythingWasErased() async {
        let model = ErasureModel(eraser: FakeEraser(count, fails: true))
        await model.load()
        #expect(await !model.erase(.everything))
        #expect(model.problem?.contains("busy") == true)
        #expect(model.erasing == nil)
    }
}
