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
        let watch = Task { await model.calls.watch() }
        defer { watch.cancel() }
        await settle { model.calls.isInCall }
        model.chooseFolder(for: .captures)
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
        model.settings.settings.ai.alwaysAllowedTools = ["notes_create", "notion_search"]
        model.removeAlwaysAllowed("notes_create")
        #expect(model.settings.settings.ai.alwaysAllowedTools == ["notion_search"])
        #expect(model.toast != nil)
    }

    @Test func namesTheAllowedTools() {
        inLanguage(.english) {
            let names = ToolNames(connections: DemoData.connections)
            #expect(names["notes_create"].title == "Create note")
            #expect(names["notion_search"].source == "Notion")
            // Not connected now, so its tools are unknown, but the connection still exists.
            #expect(names["slack_send_message"].source == "Slack")
            #expect(names["gone_do_it"].title == "gone do it")
            #expect(names["gone_do_it"].source == "Removed connection")
        }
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
