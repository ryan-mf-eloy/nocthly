import Foundation
import NocthlyCore
import Testing

@testable import ConnectionsFeature

/// The list of what is connected: one line per service, with the accounts of each.
@Suite @MainActor struct ServiceGroupTests {
    /// Google Calendar has its place among the calendars.
    private let offered = SampleCatalog.entries.map(\.id).filter { $0 != "google-calendar" }

    private func group(_ id: String, _ model: ConnectionsModel) throws -> ServiceGroup {
        try #require(model.shownGroups.first { $0.id == id })
    }

    private func isOpen(_ id: String, _ model: ConnectionsModel) -> Bool { model.shownGroups.contains { $0.id == id && model.isOpen($0) } }

    @Test func aServiceIsOneLineWhateverItsAccounts() throws {
        let model = makeModel(SampleConnections([SampleStates.notion] + SampleStates.gmails + [SampleStates.files]))
        #expect(model.shownGroups.map(\.id) == ["notion", "gmail", SampleStates.files.id.uuidString])
        #expect(try group("gmail", model).accounts.map(\.id) == SampleStates.gmails.map(\.id))
        // Only what has something inside opens: nothing can be added to a program of this Mac.
        #expect(model.shownGroups.map(model.canOpen) == [true, true, false])
    }

    @Test func oneAccountLeadsToItsPageAndMoreOpenInPlace() throws {
        let model = makeModel(SampleConnections([SampleStates.notion] + SampleStates.gmails))
        model.press(try group("gmail", model))
        #expect(model.page == .list && isOpen("gmail", model))
        model.press(try group("gmail", model))
        #expect(!isOpen("gmail", model))
        model.press(try group("notion", model))
        #expect(model.page == .detail(SampleStates.notion.id))
    }

    @Test func whatWaitsForThePersonComesFirstAndStaysThereUntilItWorks() {
        let connections = SampleConnections([SampleStates.notion, SampleStates.linear, SampleStates.gmail, SampleStates.slack])
        let model = makeModel(connections)
        #expect(model.groups.map(\.id) == ["gmail", "notion", "linear", "slack"])
        connections.set(.connecting, for: SampleStates.gmail.id)
        model.apply(connections.currentStates())
        #expect(model.groups.first?.id == "gmail")
        connections.set(.connected(toolCount: 1), for: SampleStates.gmail.id)
        model.apply(connections.currentStates())
        #expect(model.groups.map(\.id) == ["notion", "linear", "gmail", "slack"])
        // No internet is nobody's to fix.
        #expect(makeModel(SampleConnections(SampleStates.offline)).needing.isEmpty)
    }

    @Test func startsWhereThereIsSomethingToDo() {
        #expect(makeModel(SampleConnections()).tab == .add)
        let model = makeModel(SampleConnections([SampleStates.notion]))
        #expect(model.tab == .connected && model.shownOffers.isEmpty)
        model.tab = .add
        // What is connected is there for another account.
        #expect(model.shownGroups.isEmpty && model.shownOffers.map(\.id) == offered)
    }

    @Test func aSearchLooksAtBothTabs() {
        let model = makeModel(SampleConnections([SampleStates.notion, SampleStates.files] + SampleStates.gmails))
        model.tab = .add
        model.search = "GMAIL"
        // Another account of it is added on its line.
        #expect(model.shownGroups.map(\.id) == ["gmail"] && model.shownOffers.isEmpty)
        #expect(model.shownGroups.first.map(model.isOpen) == true)
        // By whose it is, and without minding accents.
        model.search = "acme"
        #expect(model.shownGroups.map(\.id) == ["gmail"] && model.shownOffers.isEmpty)
        model.search = "calendário xyz"
        #expect(model.shownGroups.isEmpty && model.shownOffers.isEmpty)
        model.search = " "
        #expect(model.shownOffers.map(\.id) == offered)
    }

    @Test func theArrowsOpenAndCloseAService() {
        let model = makeModel(SampleConnections([SampleStates.notion] + SampleStates.gmails))
        let ids = SampleStates.gmails.map(\.id)
        model.move(.down)
        model.move(.down)
        #expect(model.cursor == .service("gmail"))
        model.move(.left)
        #expect(model.opened.isEmpty)
        model.move(.right)
        #expect(model.opened == ["gmail"] && model.cursor == .service("gmail"))
        model.move(.down)
        model.move(.down)
        #expect(model.cursor == .account(ids[1]))
        model.move(.left)
        #expect(model.cursor == .service("gmail"))
        model.move(.up)
        #expect(model.cursor == .service("notion"))
        for _ in 0..<4 { model.move(.down) }
        #expect(model.cursor == .another("gmail"))
        model.activate()
        #expect(model.page == .setup(service: "gmail", connection: nil))
    }

    @Test func returnTakesTheFirstThingFound() {
        let model = makeModel(SampleConnections([SampleStates.granola]))
        #expect(!model.activate())
        model.search = "granola"
        #expect(model.activate())
        #expect(model.page == .detail(SampleStates.granola.id))
        // It is still what is on the screen until the page has covered it.
        #expect(!model.search.isEmpty)
        model.pageLeft()
        #expect(model.search.isEmpty)
    }

    /// The search opens the service by itself, so there is nothing to open: its first account is what was found.
    @Test func returnInASearchGoesToTheFirstAccount() {
        let model = makeModel(SampleConnections([SampleStates.notion] + SampleStates.gmails))
        model.search = "gmail"
        if let group = model.shownGroups.first { model.press(group) }
        #expect(model.opened.isEmpty && isOpen("gmail", model))
        model.activate()
        #expect(model.page == .detail(SampleStates.gmails[0].id))
    }

    @Test func theArrowsGoOnAfterReturnOutsideTheSearch() {
        for isFinding in [false, true] {
            let model = makeModel(SampleConnections([SampleStates.notion] + SampleStates.gmails))
            model.notch.write(in: .connections)
            model.isFinding = isFinding
            model.cursor = .service("gmail")
            model.activate()
            #expect(isOpen("gmail", model) && model.notch.hasKeyboard == !isFinding)
        }
    }

    // MARK: Accounts

    @Test func addingAnAccountShowsItAmongTheOthers() async throws {
        let connections = SampleConnections([SampleStates.notion], answer: .authorizing)
        let model = makeModel(connections)
        model.tab = .add
        model.open(SampleCatalog.entry("notion"))
        #expect(model.tab == .connected && isOpen("notion", model))
        #expect(try group("notion", model).accounts.count == 2)
        await model.finishSaving()
    }

    @Test func eachVaultIsAConnection() async throws {
        let connections = SampleConnections([SampleStates.vault])
        let model = makeModel(connections, vaults: SampleVaults(port: 27125))
        model.open(SampleCatalog.entry("obsidian"))
        let setup = try #require(model.setup)
        setup.connect(SampleVaults.list[1])
        await settle(model, connections) { setup.phase == .done }
        let saved = try #require(connections.saved.first)
        #expect(saved.config.transport == .http(url: SampleCatalog.url("https://127.0.0.1:27125/mcp/")))
        #expect(saved.config.account == SampleVaults.list[1].name && saved.secret == String(repeating: "1b", count: 32))
        #expect(model.groups.map(\.accounts.count) == [2])
    }

    @Test func aVaultAtTheSamePortSaysWhichOneIsFree() async throws {
        let connections = SampleConnections([SampleStates.vault])
        let model = makeModel(connections, vaults: SampleVaults())
        model.open(SampleCatalog.entry("obsidian"))
        let setup = try #require(model.setup), picker = try #require(setup.vaults)
        await picker.look()
        setup.connect(SampleVaults.list[1])
        await settle(model, connections) { picker.notice != nil }
        #expect(picker.notice == .samePort(SampleVaults.list[1], free: 27125))
        setup.connect(SampleVaults.list[2])
        await settle(model, connections) { picker.notice == .noPlugin(SampleVaults.list[2]) }
        #expect(connections.saved.isEmpty)
    }

    /// The one connected before vaults had names gets its name, not a twin.
    @Test func theFirstVaultKeepsItsConnection() async throws {
        let connections = SampleConnections([SampleStates.obsidian])
        let model = makeModel(connections, vaults: SampleVaults(port: 27125))
        model.open(SampleCatalog.entry("obsidian"))
        let setup = try #require(model.setup)
        await setup.vaults?.look()
        setup.connect(SampleVaults.list[0])
        await settle(model, connections) { !connections.saved.isEmpty }
        #expect(connections.saved.map(\.id) == [SampleStates.obsidian.id])
        #expect(connections.saved.first?.config.account == SampleVaults.list[0].name)
    }

    @Test func theKeyIsTheOtherWay() async throws {
        let connections = SampleConnections()
        let model = makeModel(connections, vaults: SampleVaults())
        model.open(SampleCatalog.entry("obsidian"))
        let setup = try #require(model.setup), picker = try #require(setup.vaults)
        await picker.look()
        picker.isManual = true
        model.goBack()
        #expect(picker.isShown && model.page != .list)
        picker.isManual = true
        setup.form.port = "27130"
        setup.paste = String(repeating: "0f", count: 32)
        await settle(model, connections) { !connections.saved.isEmpty }
        #expect(connections.saved.first?.config.transport == .http(url: SampleCatalog.url("https://127.0.0.1:27130/mcp/")))
    }

    @Test func theSameAccountTwiceIsSaidAndNothingIsLeftBehind() async throws {
        let connections = SampleConnections([SampleStates.notion], answer: .authorizing)
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("notion"))
        await model.finishSaving()
        let new = try #require(connections.saved.last).id
        #expect(model.fresh == [new])
        connections.hand(new, over: SampleStates.notion.id)
        model.apply(connections.currentStates())
        #expect(model.fresh.isEmpty && model.arrived == [SampleStates.notion.id])
        #expect(model.toast != nil && model.states?.count == 1)
    }

    /// The first one keeps its mark, and it is not the one to tell of any more.
    @Test func theSecondTimeAnotherAccountIsNamed() async throws {
        let connections = SampleConnections([SampleStates.notion, SampleStates.linear], answer: .authorizing)
        let model = makeModel(connections)
        for known in [SampleStates.notion, SampleStates.linear] {
            model.open(SampleCatalog.entry(known.config.catalogID ?? ""))
            await model.finishSaving()
            connections.hand(try #require(connections.saved.last).id, over: known.id)
            model.apply(connections.currentStates())
            #expect(model.toast != nil && model.arrived.contains(known.id))
        }
    }

    @Test func theGuideEndsWhenTheAccountWasThere() async throws {
        let connections = SampleConnections(SampleStates.gmails, answer: .authorizing)
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("gmail"))
        let setup = try #require(model.setup)
        await settle(model, connections) { setup.phase == .waiting }
        connections.hand(try #require(setup.connectionID), over: SampleStates.gmails[1].id)
        model.apply(connections.currentStates())
        #expect(model.page == .list && model.tab == .connected && model.toast != nil)
        #expect(model.arrived == [SampleStates.gmails[1].id])
    }

    @Test func anAccountIsNamedInItsPlace() async {
        let connections = SampleConnections(SampleStates.linears)
        let model = makeModel(connections)
        let id = SampleStates.linears[1].id
        model.startRenaming(id)
        #expect(model.page == .list && model.renaming == id)
        // The way back leaves the name first.
        #expect(model.goBack() && model.renaming == nil)
        model.startRenaming(id)
        model.finishRenaming(id, as: "Casa")
        #expect(model.names.label(of: id) == "Casa")
        await model.finishSaving()
    }

    @Test func aPageIsCalledByWhatTellsItApart() {
        let model = makeModel(SampleConnections(SampleStates.gmails + SampleStates.linears + [SampleStates.notion]))
        let (gmails, linears) = (SampleStates.gmails, SampleStates.linears)
        #expect(model.title(gmails[0].config) == "Gmail" && model.title(gmails[1].config) == gmails[1].config.name)
        #expect(linears.map { model.title($0.config) } == ["Linear", "Linear 2"])
        #expect(model.fullName(gmails[0].config) == "Gmail · ana@exemplo.com")
        #expect(model.fullName(SampleStates.notion.config) == "Notion")
        // Alone again, a number says nothing.
        #expect(makeModel(SampleConnections([linears[1]])).title(linears[1].config) == "Linear")
    }

    @Test func eachProblemHasItsWayOut() {
        let model = makeModel(SampleConnections([SampleStates.github, SampleStates.gmail]))
        #expect(ConnectionWords.sign(SampleStates.github) == .problem(.key))
        model.fix(SampleStates.github)
        #expect(model.page == .setup(service: "github", connection: SampleStates.github.id))
        #expect(Trouble(L("bia@acme.test já está conectada. Entre com outra conta.", "bia@acme.test is already connected. Sign in with another account.")) == .signIn)
    }
}
