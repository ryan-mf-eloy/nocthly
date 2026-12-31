import Foundation
import NocthlyCore
import NocthlyDemo
import Testing
@testable import SettingsFeature

private let mail = MacApp(id: "com.example.mail", name: "Mail"), chat = MacApp(id: "com.example.chat", name: "Bate-papo", isOpen: true)
private let passwords = MacApp(id: "com.apple.Passwords", name: "Senhas"), office = MacApp(id: "com.example.office", name: "Aurora Écran Studio")

private struct BrokenClips: ClipsRepository {
    struct Broken: Error {}
    func clips(matching query: String, kind: Clip.Kind?, limit: Int) throws -> [Clip] { throw Broken() }
    func clip(id: UUID) throws -> Clip? { throw Broken() }
    func kinds() throws -> Set<Clip.Kind> { throw Broken() }
    func save(_ clip: Clip, payload: ClipPayload) throws -> Clip { throw Broken() }
    func payload(of id: UUID) throws -> ClipPayload? { throw Broken() }
    func imageURL(for id: UUID) -> URL? { nil }
    func setPinned(_ isPinned: Bool, id: UUID) throws { throw Broken() }
    func delete(id: UUID) throws { throw Broken() }
    func prune(copiedBefore date: Date?, keeping limit: Int) throws { throw Broken() }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

@MainActor
@Suite("Settings of the clipboard")
struct ClipboardSettingsTests {
    private func makeModel(_ change: (inout AppServices) -> Void = { _ in }) async -> SettingsModel {
        let model = SettingsFeatureTests.makeModel(change)
        model.clipboard.find = { [mail, chat, passwords, office] }
        await model.clipboard.load()
        return model
    }

    // MARK: Apps

    @Test func passwordManagersAreShownAndCannotBeChosen() async {
        let options = await makeModel().clipboard
        #expect(options.always == [passwords])
        #expect(options.candidates.open == [chat])
        #expect(options.candidates.others == [mail, office])
    }

    @Test func anAppIsFoundByTheStartOfItsWords() async {
        let options = await makeModel().clipboard
        options.query = "ecran"
        #expect(options.candidates.others == [office])
        options.query = "stu aur"
        #expect(options.candidates.others == [office])
        options.query = "papo"
        #expect(options.candidates.open == [chat])
        options.query = "senhas"
        #expect(options.candidates.open.isEmpty && options.candidates.others.isEmpty)
        options.isChoosing = true
        options.isChoosing = false
        #expect(options.query.isEmpty)
    }

    @Test func choosingTwiceTakesItOut() async {
        let model = await makeModel(), options = model.clipboard
        options.toggle(mail)
        options.toggle(chat)
        #expect(model.settings.settings.clipboard.excludedApps == [mail.id, chat.id])
        #expect(options.chosen == [mail, chat])
        options.toggle(mail)
        #expect(options.chosen == [chat])
    }

    @Test func takingOneOutCanBeUndone() async {
        let model = await makeModel(), options = model.clipboard
        [mail, chat, office].forEach(options.toggle)
        model.stopLeavingOut(chat)
        #expect(options.chosen == [mail, office])
        #expect(model.toast != nil)
        options.putBack(chat, at: 1)
        options.putBack(chat, at: 1)
        #expect(options.chosen == [mail, chat, office])
    }

    @Test func anAppThatIsGoneStillHasAName() async {
        let model = await makeModel()
        model.settings.settings.clipboard.excludedApps = ["org.example.Ledger", passwords.id]
        #expect(model.clipboard.chosen.map(\.name) == ["Ledger"])
    }

    @Test func eachAppIsThereOnce() {
        let apps = MacApps.merge(
            open: [chat, MacApp(id: "own", name: "Nocthly", isOpen: true)], found: [MacApp(id: chat.id, name: "Bate-papo"), office, mail], own: "own"
        )
        #expect(apps == [office, chat, mail])
    }

    @Test func appsInFoldersCountButNotTheOnesInsideOthers() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, id) in [("One.app", "a.one"), ("Tools/Two.app", "a.two"), ("One.app/Contents/Helper.app", "a.helper"), ("A/B/Deep.app", "a.deep")] {
            let contents = root.appending(path: path + "/Contents", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
            try info.write(to: contents.appending(path: "Info.plist"))
        }
        try FileManager.default.createDirectory(at: root.appending(path: "Empty.app"), withIntermediateDirectories: true)
        let apps = MacApps.apps(in: root)
        #expect(Set(apps.map(\.id)) == ["a.one", "a.two"])
        #expect(Set(apps.map(\.name)) == ["One", "Two"])
        #expect(MacApps.apps(in: root.appending(path: "nowhere")).isEmpty)
    }

    // MARK: Time

    private func clip(daysAgo days: Double, isPinned: Bool = false) -> (clip: Clip, payload: ClipPayload) {
        (Clip(kind: .text, text: "\(days)", copiedAt: Date(timeIntervalSinceNow: -days * 86_400), isPinned: isPinned), ClipPayload(items: []))
    }

    @Test func aShorterTimeAsksBeforeErasing() async {
        let clips = DemoClips([clip(daysAgo: 0.1), clip(daysAgo: 3), clip(daysAgo: 20), clip(daysAgo: 25, isPinned: true)])
        let model = await makeModel { $0.clips = clips }, options = model.clipboard
        await options.keep(for: 7)
        #expect(options.shortening == .init(days: 7, count: 1), "the pinned one stays")
        #expect(model.settings.settings.clipboard.keepsDays == 30)
        options.isShortening = false
        #expect(model.settings.settings.clipboard.keepsDays == 30)
        options.shorten(to: 7)
        #expect(model.settings.settings.clipboard.keepsDays == 7)
    }

    /// Nobody knows what would go, so nothing goes without asking.
    @Test func aHistoryThatCannotBeReadIsAskedAboutToo() async {
        let model = await makeModel { $0.clips = BrokenClips() }, options = model.clipboard
        await options.keep(for: 7)
        #expect(options.shortening == .init(days: 7, count: nil))
        #expect(model.settings.settings.clipboard.keepsDays == 30)
    }

    @Test func nothingIsAskedWhenNothingWouldGo() async {
        let clips = DemoClips([clip(daysAgo: 0.1), clip(daysAgo: 25, isPinned: true)])
        let model = await makeModel { $0.clips = clips }, options = model.clipboard
        await options.keep(for: 1)
        #expect(options.shortening == nil)
        #expect(model.settings.settings.clipboard.keepsDays == 1)
        await options.keep(for: 0)
        #expect(model.settings.settings.clipboard.keepsDays == 0)
        await options.keep(for: 30)
        #expect(model.settings.settings.clipboard.keepsDays == 30)
    }

    @Test func aTimeOfOnesOwnIsInTheList() {
        #expect(ClipboardWords.days(current: 30).map(\.value) == [1, 7, 30, 0])
        #expect(ClipboardWords.days(current: 0).map(\.value) == [1, 7, 30, 0])
        #expect(ClipboardWords.days(current: 90).map(\.value) == [1, 7, 30, 90, 0])
    }

    // MARK: Pausing

    @Test func pausingAndGoingOn() async {
        let model = await makeModel(), options = model.clipboard
        let watching = Task { await options.watch() }
        defer { watching.cancel() }
        await settle { options.status != nil }
        #expect(options.status?.state == .watching)
        options.pause(for: 3_600)
        await settle { options.status?.state != .watching }
        guard case .paused(let date?) = options.status?.state else { return #expect(Bool(false)) }
        #expect(abs(date.timeIntervalSinceNow - 3_600) < 60)
        options.pause(for: nil)
        await settle { options.status?.state == .paused(until: nil) }
        #expect(options.status?.state == .paused(until: nil))
        options.resume()
        await settle { options.status?.state == .watching }
        #expect(options.status?.state == .watching)
    }

    @Test func erasingIsTheOneOfThePrivacySection() async {
        let eraser = FakeEraser(StoredDataCount(clips: 5))
        let model = await makeModel { $0.eraser = eraser }
        await model.erasure.load()
        #expect(model.erasure.count?.clips == 5)
        model.erase(.clips)
        await settle { model.toast != nil }
        #expect(model.erasure.count?.clips == 0)
    }

    @Test func searchFindsThem() {
        inLanguage(.portuguese) {
            #expect(SettingsSearch.results(for: "bitwarden") == [.clipboardApps])
            #expect(SettingsSearch.results(for: "pausar").first == .clipboardPause)
            #expect(SettingsSearch.results(for: "apagar o hist").first == .clipboardErasure)
            #expect(SettingsSearch.results(for: "prévia").first == .clipboardPreviews)
            #expect(SettingsSearch.results(for: "open graph") == [.clipboardPreviews])
        }
    }
}
