import Foundation
import NocthlyCore
import NocthlyDemo
@testable import NocthlyDesign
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
        }
    }

    @Test func offersTheNewVersion() async throws {
        let update = AppUpdate(version: try #require(AppVersion("0.2.0")), pageURL: try #require(URL(string: "https://example.com")))
        let model = UpdatesModel(checker: FakeUpdates(result: .success(update)))
        await model.check()
        #expect(model.state == .available(update))
    }

    @Test func tellsWhenThereIsNothingNewOrItFailed() async {
        let current = UpdatesModel(checker: FakeUpdates(result: .success(nil)))
        await current.check()
        #expect(current.state == .upToDate)
        let offline = UpdatesModel(checker: FakeUpdates(result: .failure(.init())))
        await offline.check()
        #expect(offline.state == .failed("offline"))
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

    @Test func settingsThatCannotBeSavedAreTold() throws {
        let blocker = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID())")
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let settings = SettingsStore(fileURL: blocker.appending(path: "settings.json"))
        let model = SettingsModel(services: .demo(), notch: NotchModel(), settings: settings, hotkeys: .inMemory())
        #expect(model.saveProblem == nil)
        settings.settings.general.userName = "Ana"
        #expect(settings.isUnsaved && model.saveProblem != nil)
        #expect(inLanguage(.english) { model.saveProblem } != inLanguage(.portuguese) { model.saveProblem })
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
        model.chooseFolder(for: .notes)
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
        #expect(model.allowedActions.last?.title == "Send message", "not the name it has for programs")

        model.stopAllowing(try #require(model.allowedActions.last))
        await settle { model.allowedActions.count == 2 }
        #expect(connections.currentStates()[2].config.policies == ["send_message": .ask])
        await settle { model.toast != nil }
        #expect(model.toast != nil)
    }

    @Test func listsKeepAValueTheyDoNotOffer() {
        #expect(FrameRates.options(current: 50).map(\.value) == [24, 30, 50, 60])
        #expect(MeetingLanguages.options(current: "nl-NL").contains { $0.value == "nl-NL" })
        #expect(MeetingLanguages.options(current: "pt-BR").filter { $0.value == "pt-BR" }.count == 1)
    }
}

@MainActor
@Suite("Settings search")
struct SettingsSearchTests {
    private func first(_ query: String) -> SettingID? { SettingsSearch.results(for: query).first }

    @Test func findsByNameInBothLanguagesWhateverTheAccents() {
        for language in AppLanguage.allCases {
            #expect(found("transparencia", in: language) == .translucency)
            #expect(found("TRANSPARÊNCIA", in: language) == .translucency)
            #expect(found("transparency", in: language) == .translucency)
            #expect(found("licen", in: language) == .licences)
        }
    }

    private func found(_ query: String, in language: AppLanguage) -> SettingID? { inLanguage(language) { first(query) } }

    @Test func findsByOtherWords() {
        #expect(first("openai") == .chatGPT)
        #expect(first("obsidian vault") == .notesFolder)
        #expect(first("dois dedos") == .opensWithPull)
        #expect(first("two fingers") == .opensWithPull)
        #expect(SettingsSearch.results(for: "dropbox") == [.place])
        #expect(SettingsSearch.results(for: "zoom teams") == [.noticesMeetings])
    }

    @Test func theTimesBeforeAMeetingAreFoundAndAdded() {
        #expect(first("lembrete") == .beforeMeetings)
        #expect(first("reminder") == .beforeMeetings)
        #expect(MeetingLeads.toggled(5, in: [10]) == [5, 10])
        #expect(MeetingLeads.toggled(10, in: [10]).isEmpty)
        #expect(MeetingLeads.summary([]) == nil)
        inLanguage(.english) { #expect(MeetingLeads.summary([30, 5]) == "5 and 30 min before, in the notch") }
    }

    @Test func theNoticesOfMeetingsAreThreeChoices() {
        var meetings = AppSettings.Meetings()
        #expect(meetings.notices == .once)
        for choice in MeetingNotices.allCases {
            meetings.notices = choice
            #expect(meetings.notices == choice)
        }
        // Coming back from "never" is a choice too.
        #expect(!meetings.detectsMeetings)
        meetings.notices = .always
        #expect(meetings.detectsMeetings && meetings.repeatsNotices)
    }

    @Test @MainActor func aMutedAppIsToldAboutAgainAndTheWayBack() throws {
        let model = makeModel()
        model.settings.settings.meetings.mutedApps = ["com.example.one", "com.example.two"]
        let app = try #require(model.mutedApps.first)
        // Not on this Mac, it still has something to be called.
        #expect(app.name == "one")
        model.unmute(app)
        #expect(model.settings.settings.meetings.mutedApps == ["com.example.two"])
        let undo = try #require(model.toast?.action)
        undo()
        #expect(model.settings.settings.meetings.mutedApps == ["com.example.one", "com.example.two"])
    }

    /// Someone who types the beginning of a name wants that one, not another that mentions it.
    @Test func theNameComesBeforeTheOtherWords() {
        inLanguage(.portuguese) {
            let found = SettingsSearch.results(for: "tela")
            #expect(found.first == .screen)
            #expect(found.contains(.automaticImages))
        }
    }

    @Test func nothingIsFoundWithoutWords() {
        #expect(SettingsSearch.results(for: "  ,").isEmpty)
        #expect(SettingsSearch.results(for: "impressora").isEmpty)
    }

    /// The list and the page use the same words, so two settings with one name would not be told apart.
    @Test func everySettingHasAName() {
        for section in SettingsSection.allCases {
            let ids = SettingID.allCases.filter { $0.section == section }
            #expect(!ids.isEmpty)
            #expect(Set(ids.map(\.words.portuguese)).count == ids.count)
            #expect(Set(ids.map(\.words.english)).count == ids.count)
        }
    }
}

@MainActor
@Suite("Going around the settings")
struct SettingsNavigationTests {
    @Test func searchOpensTheFoldAndGivesTheKeyboardBack() async {
        let model = makeModel()
        model.notch.write(in: .settings(.general))
        model.query = "suggestions"
        #expect(model.isSearching)
        model.openPicked()
        #expect(model.notch.state.route == .settings(.meetings))
        #expect(model.unfolded == [.meetings])
        #expect(model.sought == .insights)
        #expect(!model.isSearching)
        #expect(!model.notch.hasKeyboard)
    }

    @Test func theArrowsStayInTheList() {
        let model = makeModel()
        model.query = "openai"
        model.pick(-1)
        #expect(model.picked == 0)
        for _ in 0..<50 { model.pick(1) }
        #expect(model.picked == model.found.count - 1)
        model.query = "opena"
        #expect(model.picked == 0)
    }

    @Test func theSectionsHaveAFirstAndALast() {
        let model = makeModel()
        model.open(.general)
        model.move(-1, from: .general)
        #expect(model.notch.state.route == .settings(.general))
        model.move(1, from: .general)
        #expect(model.notch.state.route == .settings(.appearance))
        model.open(.privacy)
        model.move(1, from: .privacy)
        #expect(model.notch.state.route == .settings(.privacy))
    }

    @Test func openingASectionLeavesTheLicences() {
        let model = makeModel()
        model.show(.licences)
        model.open(.ai)
        #expect(model.page == .sections)
    }

    @Test func aFoldOpensAndCloses() {
        var unfolded: Set<SettingsFold> = []
        unfolded[isOpen: .shortcuts] = true
        #expect(unfolded[isOpen: .shortcuts] && !unfolded[isOpen: .meetings])
        unfolded[isOpen: .shortcuts] = false
        #expect(unfolded.isEmpty)
    }
}

@Suite("Licences")
struct LicencesTests {
    private let rule = String(repeating: "=", count: 80)

    @Test func readsTheFileThatGoesInsideTheApp() throws {
        let text = """
            Nocthly includes software written by others, under the licences below.

            \(rule)
            swift-sdk: LICENSE
            \(rule)

            Apache License
            ====
            and more

            \(rule)
            swift-nio: LICENSE.txt
            \(rule)

            Apache License

            \(rule)
            swift-nio: Sources/CNIOLLHTTP/LICENSE
            \(rule)

            Permission is hereby granted, free of charge, to any person
            """
        let licences = Licences.read(text)
        let sdk = try #require(licences.first { $0.name == "MCP Swift SDK" })
        #expect(sdk.kind == "Apache-2.0, MIT")
        #expect(sdk.texts == ["Apache License\n====\nand more"])
        let nio = try #require(licences.first { $0.name == "swift-nio" })
        #expect(nio.kind == "Apache-2.0")
        #expect(nio.texts.count == 2)
    }

    /// The file of the app, against the packages it is built from. `scripts/notices.sh` writes it.
    @Test func theAppCarriesTheLicenceOfEveryPackage() throws {
        struct Pins: Decodable {
            struct Pin: Decodable { var identity: String }
            var pins: [Pin]
        }
        let kit = (0..<3).reduce(URL(filePath: #filePath).resolvingSymlinksInPath()) { folder, _ in folder.deletingLastPathComponent() }
        let resolved = try JSONDecoder().decode(Pins.self, from: Data(contentsOf: kit.appending(path: "Package.resolved")))
        let notices = try String(contentsOf: kit.appending(path: "../../App/Resources/THIRD_PARTY_NOTICES.txt"), encoding: .utf8).lowercased()
        // The last one is C code inside Yams, whose own licence does not mention it.
        for name in resolved.pins.map(\.identity) + ["fluidaudio", "keyboardshortcuts", "swift-markdown", "swift-cmark", "libyaml"] {
            #expect(notices.contains("=\n\(name)"), "\(name)")
        }
    }

    /// The speech models are not in the file: they are only downloaded if the person wants them.
    @Test func whatIsNotInTheFileIsStillNamed() {
        let licences = Licences.read(nil)
        #expect(licences.contains { $0.kind == "OpenMDW-1.1" })
        #expect(licences.count == ThirdParty.all.count)
        #expect(licences.allSatisfy { $0.texts.isEmpty })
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
