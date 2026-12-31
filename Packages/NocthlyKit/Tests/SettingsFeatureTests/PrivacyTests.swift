import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

@MainActor
@Suite("Permissions")
struct PermissionTests {
    @Test func eachStatusHasItsAction() {
        #expect(PermissionPresentation(.microphone, status: .notDetermined).action == .request)
        #expect(PermissionPresentation(.microphone, status: .denied).action == .openSettings)
        #expect(PermissionPresentation(.systemAudio, status: .unknown).action == .openSettings)
        #expect(PermissionPresentation(.microphone, status: .granted).action == nil)
        #expect(PermissionPresentation(.microphone, status: .granted).isGranted)
        #expect(PermissionPresentation(.microphone, status: nil).action == nil)
    }

    @Test func everyPermissionSaysWhy() {
        #expect(Set(PermissionsModel.order) == Set(PermissionKind.allCases))
        for language in AppLanguage.allCases {
            inLanguage(language) {
                let rows = PermissionKind.allCases.map { PermissionPresentation($0, status: .notDetermined) }
                #expect(Set(rows.map(\.title)).count == rows.count)
                #expect(rows.allSatisfy { !$0.reason.isEmpty && !$0.symbol.isEmpty })
            }
        }
    }

    @Test func asksWhenItCan() async {
        let service = FakePermissions([:])
        let model = PermissionsModel(service: service)
        await model.refresh()
        await model.act(on: .microphone)
        #expect(model.statuses[.microphone] == .granted)
        #expect(model.waiting.isEmpty)
        #expect(model.hasAnyGranted)
    }

    @Test func opensSettingsWhenDeniedAndWaitsForTheAnswer() async {
        let service = FakePermissions([.calendar: .denied])
        let model = PermissionsModel(service: service)
        await model.refresh()
        await model.act(on: .calendar)
        #expect(service.opened.withLock { $0 } == [.calendar])
        #expect(model.waiting == [.calendar])

        service.statuses.withLock { $0[.calendar] = .granted }
        await model.refresh()
        #expect(model.waiting.isEmpty)
    }

    @Test func doesNotWaitForWhatMacOSNeverTells() async {
        let model = PermissionsModel(service: FakePermissions([.systemAudio: .unknown]))
        await model.refresh()
        await model.act(on: .systemAudio)
        #expect(model.waiting.isEmpty)
    }
}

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
            #expect(text.contains("AI keys"))
            #expect(text.hasSuffix("This cannot be undone."))
        }
    }

    @Test func warnsAboutTheMirroredFilesOnlyWhenTheyGo() {
        inLanguage(.portuguese) {
            #expect(ErasureText.consequence(.notes, count, isMirrored: true).contains("pasta espelho"))
            #expect(!ErasureText.consequence(.notes, count, isMirrored: false).contains("pasta espelho"))
            #expect(!ErasureText.consequence(.meetings, count, isMirrored: true).contains("pasta espelho"))
            #expect(!ErasureText.consequence(.everything, StoredDataCount(), isMirrored: true).contains("pasta espelho"))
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

    /// Another service with the same name must not inherit what was allowed to the one that is gone.
    @Test func erasingEverythingTakesBackWhatWasAllowedToConnections() async {
        let model = makeModel { $0.connections = DemoConnections([]) }
        model.settings.settings.ai.alwaysAllowedTools = ["notes_create", "notion_create_page"]
        model.erase(.conversations)
        await settle { model.toast != nil }
        #expect(model.settings.settings.ai.alwaysAllowedTools == ["notes_create", "notion_create_page"])
        model.toast = nil
        model.erase(.everything)
        await settle { model.toast != nil }
        #expect(model.settings.settings.ai.alwaysAllowedTools == ["notes_create"])
    }

    @Test func explainsWhenNotEverythingWasErased() async {
        let model = ErasureModel(eraser: FakeEraser(count, fails: true))
        await model.load()
        #expect(await !model.erase(.everything))
        #expect(model.problem?.contains("busy") == true)
        #expect(model.erasing == nil)
    }
}
