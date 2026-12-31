import Foundation
import NocthlyCore
import NocthlyDemo
import NocthlyDesign
import Testing
@testable import SettingsFeature

@Suite("Aliases")
struct AliasListTests {
    private func expectAdded(
        _ list: inout AliasList, _ text: String, besides name: String = "", _ isExpected: Bool, at location: SourceLocation = #_sourceLocation
    ) {
        let isAdded = list.add(text, besides: name)
        #expect(isAdded == isExpected, sourceLocation: location)
    }

    @Test func takesOneOrSeveralAtOnce() {
        var list = AliasList()
        expectAdded(&list, "  Bia ", true)
        expectAdded(&list, "Bea, Dona   Beatriz;", true)
        #expect(list.names == ["Bia", "Bea", "Dona Beatriz"])
    }

    @Test func leavesOutRepeatedOnesWhateverTheAccents() {
        var list = AliasList(["João"])
        expectAdded(&list, "joao", false)
        expectAdded(&list, " , ", false)
        expectAdded(&list, "Maria", besides: "MARIA", false)
        #expect(list.names == ["João"])
    }

    @Test func hasLimits() {
        var list = AliasList()
        list.add((1...30).map(String.init).joined(separator: ","))
        #expect(list.names.count == AliasList.limit)
        #expect(list.isFull)
        expectAdded(&list, "one more", false)
        list.remove("1")
        expectAdded(&list, String(repeating: "a", count: 200), true)
        #expect(list.names.last?.count == AliasList.longest)
    }

    @Test func removesTheLast() {
        var list = AliasList(["a", "b"])
        let last = list.removeLast()
        #expect(last == "b")
        #expect(list.names == ["a"])
    }
}

@MainActor
@Suite("Updates")
struct UpdatesTests {
    @Test func saysNothingIsAskedUntilTheButtonIsPressed() {
        inLanguage(.english) {
            let model = UpdatesModel(checker: FakeUpdates(result: .success(nil)))
            #expect(model.version == "Version 0.1.0")
            #expect(model.state == .idle)
            #expect(model.message == "Asks GitHub only when you press the button.")
        }
    }

    @Test func offersTheNewVersion() async throws {
        let update = AppUpdate(version: try #require(AppVersion("0.2.0")), pageURL: try #require(URL(string: "https://example.com")))
        let model = UpdatesModel(checker: FakeUpdates(result: .success(update)))
        await model.check()
        #expect(model.state == .available(update))
        #expect(model.message.contains("0.2.0"))
    }

    @Test func tellsWhenThereIsNothingNewOrItFailed() async {
        let current = UpdatesModel(checker: FakeUpdates(result: .success(nil)))
        await current.check()
        #expect(current.state == .upToDate)
        let offline = UpdatesModel(checker: FakeUpdates(result: .failure(.init())))
        await offline.check()
        #expect(offline.state == .failed("offline"))
        #expect(offline.message == "offline")
    }
}

@MainActor
@Suite("Settings")
struct SettingsModelTests {
    @Test func openAtLoginOnlyChangesWhenMacOSAgrees() {
        let system = FakeSystem()
        let model = makeModel { $0.system = system }
        system.refusesLogin = true
        model.launchesAtLogin = true
        #expect(!model.settings.settings.general.launchAtLogin)
        #expect(model.loginProblem?.contains("refused") == true)
        system.refusesLogin = false
        model.launchesAtLogin = true
        #expect(model.settings.settings.general.launchAtLogin)
        #expect(model.loginProblem == nil)
    }

    /// The person can change it in System Settings too.
    @Test func openAtLoginShowsWhatMacOSSays() {
        let system = FakeSystem()
        system.launchesAtLogin = false
        let model = makeModel { $0.system = system }
        model.settings.settings.general.launchAtLogin = true
        model.readLaunchAtLogin()
        #expect(!model.launchesAtLogin)
        model.launchesAtLogin = true
        #expect(model.launchesAtLogin)
        #expect(system.launchesAtLogin == true)
    }

    @Test func theFolderWindowKeepsThePanelOpen() async {
        let system = FakeSystem()
        let model = makeModel { $0.system = system }
        system.folder = URL(filePath: "/tmp/vault")
        system.isPinnedWhilePicking = { model.notch.isPinned }
        model.chooseFolder(for: .mirror)
        await settle { model.settings.settings.notes.mirrorFolder != nil }
        #expect(model.settings.settings.notes.mirrorFolder == system.folder)
        #expect(system.wasPinned == true)
        #expect(!model.notch.isPinned)
    }

    @Test func warnsBeforeTheFolderWindowDuringACall() async {
        let system = FakeSystem()
        let model = makeModel {
            $0.system = system
            $0.meetingControl = DemoMeetingControl(live: DemoData.live)
        }
        model.chooseFolder(for: .captures)
        await settle { model.folderWaiting != nil }
        #expect(model.folderWaiting == .captures)
        #expect(system.wasPinned == nil)
    }

    @Test func cancellingTheFolderWindowChangesNothing() async {
        let model = makeModel { $0.system = FakeSystem() }
        let folder = URL(filePath: "/tmp/old")
        model.settings.settings.capture.folder = folder
        model.chooseFolder(for: .captures)
        await settle { !model.notch.isPinned }
        #expect(model.settings.settings.capture.folder == folder)
    }

    @Test func removingAnAllowedToolIsImmediate() {
        let model = makeModel()
        model.settings.settings.ai.alwaysAllowedTools = ["notes_create", "notes_update"]
        model.stopAllowing(AllowedAction(native: "notes_create"))
        #expect(model.settings.settings.ai.alwaysAllowedTools == ["notes_update"])
        #expect(model.toast != nil)
    }

    @Test func aConnectionsToolGoesBackToAsking() async throws {
        var states = DemoData.connections
        states[0].config.policies["notion-search"] = .allow
        // Not connected now, so its tools are unknown.
        states[2].config.policies["send_message"] = .allow
        let connections = DemoConnections(states)
        let model = makeModel { $0.connections = connections }
        model.settings.settings.ai.alwaysAllowedTools = ["notes_create"]
        let watching = Task { await model.watchConnections() }
        defer { watching.cancel() }
        await settle { model.allowedActions.count == 3 }
        #expect(model.allowedActions.map(\.source) == ["Nocthly", "Notion", "Slack"])
        #expect(model.allowedActions.last?.title == "send_message")

        model.stopAllowing(try #require(model.allowedActions.last))
        await settle { model.allowedActions.count == 2 }
        #expect(connections.currentStates()[2].config.policies == ["send_message": .ask])
        await settle { model.toast != nil }
        #expect(model.toast != nil)
    }

    @Test func foldersReadLikeInFinder() {
        let home = URL(filePath: "/Users/bia/")
        #expect(FolderText.path(URL(filePath: "/Users/bia/Notes/"), home: home) == "~/Notes")
        #expect(FolderText.path(URL(filePath: "/Users/bia"), home: home) == "~")
        #expect(FolderText.path(URL(filePath: "/Users/biaggi/Notes"), home: home) == "/Users/biaggi/Notes")
        #expect(FolderText.path(URL(filePath: "/Volumes/Disk"), home: home) == "/Volumes/Disk")
    }

    @Test func listsKeepAValueTheyDoNotOffer() {
        #expect(FrameRates.options(current: 50).map(\.value) == [24, 30, 50, 60])
        #expect(MeetingLanguages.options(current: "nl-NL").contains { $0.value == "nl-NL" })
        #expect(MeetingLanguages.options(current: "pt-BR").filter { $0.value == "pt-BR" }.count == 1)
    }
}

@MainActor
@Suite("Settings scenes")
struct SettingsScenesTests {
    @Test func haveUniqueNamesAndLeaveTheLanguageAlone() {
        for language in AppLanguage.allCases {
            let scenes = inLanguage(language) {
                let scenes = SettingsScenes.all()
                #expect(AppLanguage.current == language)
                return scenes
            }
            #expect(Set(scenes.map(\.name)).count == scenes.count)
        }
    }
}
