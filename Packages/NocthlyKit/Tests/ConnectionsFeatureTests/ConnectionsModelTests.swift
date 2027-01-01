import Foundation
import NocthlyCore
import NocthlyDemo
import Testing

@testable import ConnectionsFeature

/// A model over connections in memory, as the screen has it.
@MainActor
func makeModel(_ connections: SampleConnections, clipboard: SampleClipboard = SampleClipboard(), vaults: SampleVaults? = nil) -> ConnectionsModel {
    var services = AppServices.demo()
    services.vaults = vaults
    services.connections = connections
    let model = ConnectionsModel(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil), clipboard: clipboard)
    model.apply(connections.currentStates())
    return model
}

/// Lets the tasks the model started run, and gives it the news as the screen would.
@MainActor
func settle(_ model: ConnectionsModel, _ connections: SampleConnections, until done: () -> Bool) async {
    for _ in 0..<2_000 where !done() {
        await Task.yield()
        model.apply(connections.currentStates())
    }
    #expect(done())
}

@Suite @MainActor struct ConnectionsModelTests {
    // MARK: Following

    @Test func followsTheStatesWhileOnScreen() async {
        let connections = SampleConnections([SampleStates.notion])
        #expect(makeModel(SampleConnections(isSilent: true)).states?.isEmpty == true)
        let onScreen = makeModel(connections)
        let watching = Task { await onScreen.watch() }
        connections.set(.failed(message: "x"), for: SampleStates.notion.id)
        for _ in 0..<2_000 where onScreen.states?.first?.status != .failed(message: "x") { await Task.yield() }
        #expect(onScreen.states?.first?.status == .failed(message: "x"))
        watching.cancel()
        await watching.value
    }

    @Test func aBorrowedNameIsNotTheService() {
        var state = SampleStates.notion
        state.config.transport = SampleCatalog.entry("linear").transport
        #expect(makeModel(SampleConnections([state])).service(of: state.config) == nil)
    }

    @Test func leavesTheDetailOfAConnectionThatIsGone() {
        let model = makeModel(SampleConnections([SampleStates.notion]))
        model.go(to: .detail(SampleStates.notion.id))
        model.apply([])
        #expect(model.page == .list)
        #expect(!model.goBack())
    }

    // MARK: One click

    @Test func oneClickPutsTheServiceOnTheListAtOnce() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("notion"))
        #expect(model.page == .list && model.tab == .connected)
        let id = try #require(model.states?.first).id
        #expect(model.states?.map(\.status) == [.connecting])
        #expect(model.shownGroups.map(\.id) == ["notion"])

        await settle(model, connections) { model.states?.first?.status == .authorizing }
        #expect(model.states?.count == 1 && model.fresh == [id])
        connections.set(.connected(toolCount: 3), for: id)
        await settle(model, connections) { model.fresh.isEmpty }
        #expect(model.arrived == [id])
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("notion"))
        await settle(model, connections) { model.states?.first?.status == .authorizing }
        model.stop(try #require(model.states?.first).id)
        #expect(model.states?.isEmpty == true && model.shownGroups.isEmpty)
        await model.finishSaving()
        #expect(connections.currentStates().isEmpty)
    }

    @Test func stoppingAConnectionThatWorkedKeepsIt() async {
        let connections = SampleConnections([SampleStates.linear])
        let model = makeModel(connections)
        model.stop(SampleStates.linear.id)
        await settle(model, connections) { model.states?.first?.status == .disconnected }
    }

    @Test func aServiceThatCannotBeSavedGoesBackToTheCatalogue() async {
        let connections = SampleConnections(refusal: "sem espaço")
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("notion"))
        await model.finishSaving()
        #expect(model.states?.isEmpty == true)
        #expect(model.toast != nil)
    }

    @Test func anotherAccountGetsAnotherName() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        model.open(SampleCatalog.entry("notion"))
        #expect(model.states?.map(\.config.name) == ["Notion", "Notion 2"])
        await model.finishSaving()
    }

    // MARK: The field

    @Test func aPastedAddressConnectsAndKeepsItsLogo() async throws {
        let connections = SampleConnections()
        let model = makeModel(connections)
        model.paste = "mcp.example.com/mcp"
        let id = model.pasteID
        model.submitPaste()
        #expect(model.paste.isEmpty && model.pasted == .nothing)
        await model.finishSaving()
        #expect(connections.saved.map(\.id) == [id])
        #expect(connections.saved.map(\.config.auth) == [.oauth])
        #expect(connections.saved.map(\.config.name) == ["Example"])
    }

    @Test func aKeyGoesWithTheAddress() async {
        let connections = SampleConnections()
        let model = makeModel(connections)
        model.paste = "https://mcp.example.com/mcp"
        model.usesKey = true
        model.submitPaste()
        // Nothing is sent without the key that was announced.
        #expect(connections.saved.isEmpty && model.paste == "https://mcp.example.com/mcp")
        model.key = " abc "
        model.submitPaste()
        await model.finishSaving()
        #expect(connections.saved.map(\.secret) == ["abc"])
        #expect(connections.saved.map(\.config.auth) == [.header(name: "Authorization", prefix: "Bearer ")])
        #expect(model.key.isEmpty)
    }

    @Test func pastingWhatIsConnectedOpensIt() {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        model.paste = "notion"
        #expect(model.pastedMatch?.id == SampleStates.notion.id)
        model.submitPaste()
        #expect(model.page == .detail(SampleStates.notion.id))
        #expect(connections.saved.isEmpty)
    }

    @Test func aPastedServiceCanBeConnectedToSomebodyElse() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        model.paste = "notion"
        model.addPastedAccount()
        #expect(model.paste.isEmpty && model.shownGroups.first?.accounts.count == 2)
        await model.finishSaving()
        // With two of them, what was pasted leads to the choice.
        model.opened = []
        model.paste = "notion"
        model.submitPaste()
        #expect(model.page == .list && model.shownGroups.first.map(model.isOpen) == true)
    }

    @Test func theClipboardIsOnlyOfferedWhenItMakesSense() {
        let model = makeModel(SampleConnections(), clipboard: SampleClipboard(content: "https://mcp.linear.com/mcp"))
        #expect(model.offer == nil)
        model.offerClipboard()
        #expect(model.offerName == "Linear")
        #expect(model.paste.isEmpty)
        model.pasteFromClipboard()
        #expect(model.pasted == .service(SampleCatalog.entry("linear")) && model.offer == nil)

        let other = makeModel(SampleConnections(), clipboard: SampleClipboard(content: "comprar pão e leite"))
        other.offerClipboard()
        #expect(other.offer == nil)

        // What macOS guards is offered without a name, and read only with the click.
        let guarded = makeModel(SampleConnections(), clipboard: SampleClipboard(content: "senha", isReadable: false))
        guarded.offerClipboard()
        #expect(guarded.offer == .unread && guarded.offerName == nil)
    }

    // MARK: Commands

    @Test func aCommandIsNotSavedBeforeItWasSeen() async {
        let connections = SampleConnections()
        let model = makeModel(connections)
        model.paste = "npx -y server"
        model.submitPaste()
        #expect(model.page == .review)
        #expect(model.review?.items.map(\.connection.config.transport.commandLine) == ["npx -y server"])
        #expect(connections.saved.isEmpty)

        // Saying no keeps the text.
        model.goBack()
        model.pageLeft()
        #expect(model.page == .list && model.review == nil)
        #expect(model.paste == "npx -y server")
        #expect(connections.saved.isEmpty)

        model.submitPaste()
        model.confirmReview()
        await settle(model, connections) { model.page == .list }
        #expect(connections.saved.map(\.config.name) == ["Server"])
        #expect(model.paste.isEmpty)
    }

    @Test func aChangedCommandIsShownAgainAndOtherChangesAreNot() async {
        let connections = SampleConnections([SampleStates.files])
        let model = makeModel(connections)
        model.edit(SampleStates.files)
        model.submitServer()
        #expect(model.page != .review)
        await settle(model, connections) { model.page == .detail(SampleStates.files.id) }

        model.edit(SampleStates.files)
        model.server.variables[0].value = "debug"
        model.submitServer()
        #expect(model.page == .review)
        model.goBack()
        #expect(model.page == .server(SampleStates.files.id) && model.server.variables[0].value == "debug")
        model.submitServer()
        model.confirmReview()
        await settle(model, connections) { model.page == .detail(SampleStates.files.id) }
        guard case .stdio(_, _, let environment)? = connections.saved.last?.config.transport else { return #expect(Bool(false)) }
        #expect(environment == ["LOG_LEVEL": "debug"])
    }

    /// Such a service has no guide, and what it turns out to need has to be asked for all the same.
    @Test func aOneClickServiceThatNeedsMoreGetsTheFieldsOfAServer() async {
        let notion = SampleStates.notion
        let connections = SampleConnections([notion])
        let model = makeModel(connections)
        #expect(!model.canEdit(notion.config))
        model.edit(notion, signIn: .key)
        #expect(model.page == .server(notion.id) && model.setup == nil && model.server.signIn == .key)
        model.edit(notion, signIn: .browser)
        #expect(model.page == .server(notion.id) && model.server.needsClient)
        model.server.clientID = "mine"
        model.submitServer()
        await settle(model, connections) { model.page == .detail(notion.id) }
        #expect(connections.saved.last?.config.auth == .oauthClient(clientID: "mine", scopes: []))
        #expect(connections.saved.last?.config.catalogID == "notion")
    }

    @Test func aFailureKeepsWhatWasTyped() async {
        let connections = SampleConnections([SampleStates.files], refusal: "sem espaço")
        let model = makeModel(connections)
        model.edit(SampleStates.files)
        model.server.variables[0].value = "debug"
        model.submitServer()
        model.confirmReview()
        await settle(model, connections) { model.failure == "sem espaço" }
        #expect(model.page == .review && model.review?.items.count == 1)
        #expect(model.server.variables[0].value == "debug")
        #expect(!model.isSaving)
    }

    @Test func nothingTypedStaysAfterLeaving() {
        let model = makeModel(SampleConnections([SampleStates.files]))
        model.edit(SampleStates.files)
        model.server.key = "secret"
        model.goBack()
        model.pageLeft()
        #expect(model.server == CustomServerForm() && model.setup == nil && model.review == nil)
    }

    @Test func addsOnlyWhatWasChosen() async {
        let connections = SampleConnections([SampleStates.files])
        let model = makeModel(connections)
        model.paste = SampleStates.configuration
        model.submitPaste()
        #expect(model.page == .review)
        let sentry = model.review?.items.last?.id
        model.review?.toggle(sentry ?? UUID())
        model.confirmReview()
        await settle(model, connections) { model.page == .list }
        // The first one is connected already.
        #expect(connections.saved.map(\.config.name) == ["Postgres"])
    }

    // MARK: Changes

    @Test func aChangeShowsAtOnceAndIsSaved() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        let id = SampleStates.notion.id
        model[isEnabled: id] = false
        model.startRenaming(id)
        #expect(model.renaming == id)
        model.finishRenaming(id, as: "  Casa ")
        model.finishRenaming(id, as: " ")
        model.finishRenaming(id, as: nil)
        #expect(model.renaming == nil)
        #expect(model.states?.first?.config.isEnabled == false)
        // News from before the change does not undo it.
        model.apply([SampleStates.notion])
        #expect(model.states?.first?.config.name == "Casa")
        await model.finishSaving()
        #expect(connections.currentStates().first?.config.name == "Casa")
        #expect(connections.currentStates().first?.status == .disconnected)
    }

    @Test func aRefusedChangeGoesBackAndSaysWhy() async {
        let connections = SampleConnections([SampleStates.notion], refusal: "sem espaço")
        let model = makeModel(connections)
        model[isEnabled: SampleStates.notion.id] = false
        await model.finishSaving()
        #expect(model.states?.first?.config.isEnabled == true)
        #expect(model.toast != nil)
    }

    @Test func signingOutForgetsTheAccount() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        model.ask(.signOut)
        #expect(model.isAsking)
        model.confirm(SampleStates.notion.id)
        await model.finishSaving()
        #expect(connections.saved.map(\.config.auth) == [.none, .oauth])
        #expect(connections.saved.allSatisfy { !$0.config.isEnabled })
    }

    @Test func forgettingAKeyErasesIt() async {
        let connections = SampleConnections([SampleStates.github])
        let model = makeModel(connections)
        model.signOut(SampleStates.github.id)
        await model.finishSaving()
        #expect(connections.saved.map(\.secret) == [""])
        #expect(model.states?.first?.config.isEnabled == false)
    }

    @Test func removingWaitsForAYes() async {
        let connections = SampleConnections([SampleStates.files, SampleStates.notion])
        let model = makeModel(connections)
        model.go(to: .detail(SampleStates.files.id))
        model.ask(.remove)
        #expect(model.states?.count == 2)
        model.confirm(SampleStates.files.id)
        #expect(model.page == .list && model.states?.map(\.id) == [SampleStates.notion.id])
        await model.finishSaving()
        #expect(connections.currentStates().map(\.id) == [SampleStates.notion.id])
        #expect(model.toast != nil)
    }

    // MARK: Tools

    @Test func aGroupIsDecidedAtOnceAndSavedOnce() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        let id = SampleStates.notion.id
        #expect(model[policy: .read, in: id] == .allow && model[policy: .write, in: id] == .ask)
        model[policy: .write, in: id] = .block
        #expect(model[policy: .write, in: id] == .block)
        await model.finishSaving()
        #expect(connections.saved.count == 1)
        #expect(connections.saved.first?.config.policies.count == 5)
    }

    @Test func aGroupWhoseToolsDifferIsMixed() async {
        let connections = SampleConnections([SampleStates.files])
        let model = makeModel(connections)
        let id = SampleStates.files.id
        #expect(model[policy: .write, in: id] == nil)
        model[policy: .write, in: id] = .allow
        #expect(model[policy: .write, in: id] == .allow)
        // The exceptions that were lost can come back.
        #expect(model.toast != nil)
        await model.finishSaving()
        model[tool: "files_move_file", in: id] = .block
        #expect(model[policy: .write, in: id] == nil)
        await model.finishSaving()
        #expect(connections.saved.last?.config.policies == ["write_file": .allow, "move_file": .block])
    }

    @Test func nothingLetsAToolDeleteWithoutAsking() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = makeModel(connections)
        model[policy: .destructive, in: SampleStates.notion.id] = .allow
        #expect(model[policy: .destructive, in: SampleStates.notion.id] == .ask)
        await model.finishSaving()
        #expect(connections.saved.isEmpty)
    }

    @Test func theCatalogueFillsItsRows() {
        for count in 1...24 {
            let columns = CatalogGrid.columns(count), last = count % columns == 0 ? columns : count % columns
            #expect((5...8).contains(columns))
            #expect(count <= 8 || last * 2 > columns)
        }
    }

    @Test func aQuestionGoesToTheAssistant() throws {
        let model = makeModel(SampleConnections([SampleStates.notion]))
        for entry in SampleCatalog.entries { #expect(ConnectionWords.examples(entry.id, name: entry.name).count > 1) }
        let question = try #require(model.examples(for: SampleStates.notion).first)
        model.tryOut(question)
        #expect(model.services.handoff.take()?.text == question)
    }
}

@Suite @MainActor struct SetupModelTests {
    private let token = "github_pat_11ABCDEFG0aBcDeFgHiJkL"
    private let client = (id: "7184920365.8102937465", secret: "0a1b2c3d4e5f60718293a4b5c6d7e8f9")

    private func open(_ service: String, _ connections: SampleConnections) throws -> (ConnectionsModel, SetupModel) {
        let model = makeModel(connections)
        model.open(SampleCatalog.entry(service))
        return (model, try #require(model.setup))
    }

    @Test func goesThroughTheGuideAndBack() throws {
        let (model, setup) = try open("slack", SampleConnections())
        #expect(model.page == .setup(service: "slack", connection: nil) && setup.step == 0)
        #expect(setup.steps.first?.page != nil)
        setup.advance()
        setup.advance()
        #expect(setup.step == 1 && setup.isAtTheEnd)
        model.goBack()
        #expect(setup.step == 0 && model.page != .list)
        setup.advance(toEnd: true)
        #expect(setup.isAtTheEnd)
        model.goBack()
        model.goBack()
        #expect(model.page == .list)
    }

    @Test func aKnownValueIsEnoughToConnect() async throws {
        let connections = SampleConnections(answer: .connected(toolCount: 3))
        let (model, setup) = try open("github", connections)
        setup.paste = token
        #expect(setup.paste.isEmpty && setup.isBusy)
        await settle(model, connections) { setup.phase == .done }
        #expect(connections.saved.map(\.secret) == [token])
        for _ in 0..<5_000 where model.page != .detail(connections.saved[0].id) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.page == .detail(connections.saved[0].id))
    }

    // MARK: Two ways in

    @Test func gitHubIsSignedInToOrGivenAToken() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let (model, setup) = try open("github", connections)
        #expect(setup.form.entry.signIn == .ownClient && setup.otherWays.map(\.signIn) == [.token])
        setup.use(setup.otherWays[0])
        #expect(setup.form.entry.signIn == .token && setup.otherWays.map(\.signIn) == [.ownClient] && setup.step == 0)
        setup.use(setup.otherWays[0])
        setup.advance(toEnd: true)
        #expect(setup.step == 2)
        setup.paste = "Ov23liAbCdEfGhIjKlMn 0a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d"
        await settle(model, connections) { setup.phase == .waiting }
        #expect(connections.saved.map(\.config.auth) == [.oauthClient(clientID: "Ov23liAbCdEfGhIjKlMn", scopes: ["read"])])
        // Changing one's mind while the browser is open leaves nothing behind.
        setup.use(setup.otherWays[0])
        #expect(setup.phase == .filling && setup.form.entry.signIn == .token)
        await settle(model, connections) { connections.currentStates().isEmpty }
    }

    @Test func aCopyWithItsOwnAppOnlyNeedsAClick() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = makeModel(connections)
        model.open(SampleCatalog.gitHub(shipped: true))
        let setup = try #require(model.setup)
        #expect(connections.saved.isEmpty && setup.steps.isEmpty && !setup.hasGuide && setup.isAtTheEnd)
        #expect(setup.otherWays == [SampleCatalog.gitHubByToken])
        setup.submit()
        await settle(model, connections) { setup.phase == .waiting }
        #expect(connections.saved.map(\.config.auth) == [.oauthClient(clientID: "Ov23liNocthly", scopes: ["repo"])])
        #expect(connections.saved.map(\.secret) == [nil])
    }

    @Test func waitsForBothValuesInAnyOrder() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let (model, setup) = try open("slack", connections)
        let inputs = setup.form.entry.inputs
        setup.paste = client.secret
        #expect(!setup.isBusy && inputs.map(setup.has) == [false, true] && setup.next?.kind == .clientID)
        setup.paste = "Client ID: \(client.id)"
        await settle(model, connections) { setup.phase == .waiting }
        #expect(connections.saved.map(\.config.auth) == [.oauthClient(clientID: client.id, scopes: ["read"])])
        #expect(connections.saved.map(\.secret) == [client.secret])
    }

    @Test func aValueOfAnotherShapeIsTakenWithAClick() async throws {
        let connections = SampleConnections(answer: .failed(message: "refused"))
        let (model, setup) = try open("github", connections)
        setup.use(try #require(setup.otherWays.first))
        for key in ["a key", "one-two-three", "another-one-here"] {
            setup.paste = key
            #expect(!setup.isBusy && setup.paste == key)
            setup.accept()
            if key == "a key" { #expect(setup.hint != nil && !setup.isBusy) } else {
                await settle(model, connections) { setup.phase == .failed("refused") }
            }
        }
        // A second try changes the same connection.
        #expect(connections.currentStates().count == 1)
        #expect(connections.saved.map(\.secret) == ["one-two-three", "another-one-here"])
        // One that never worked does not stay.
        model.goBack()
        #expect(model.states?.isEmpty == true || model.page == .setup(service: "github", connection: nil))
        model.goBack()
        await settle(model, connections) { connections.currentStates().isEmpty }
    }

    @Test func leavingWhileTheBrowserIsOpenLetsItFinish() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let (model, setup) = try open("slack", connections)
        setup.paste = "\(client.id) \(client.secret)"
        await settle(model, connections) { setup.phase == .waiting }
        model.goBack()
        model.pageLeft()
        #expect(model.page == .list && model.fresh.count == 1)
        connections.set(.connected(toolCount: 1), for: try #require(connections.currentStates().first).id)
        model.apply(connections.currentStates())
        #expect(model.page == .list && model.arrived.count == 1)
    }

    @Test func cancellingKeepsWhatWasPasted() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let (model, setup) = try open("slack", connections)
        setup.advance()
        setup.paste = "\(client.id) \(client.secret)"
        await settle(model, connections) { setup.phase == .waiting }
        setup.cancel()
        #expect(setup.phase == .filling && setup.form.problems.isEmpty)
        await settle(model, connections) { connections.currentStates().isEmpty }
    }

    @Test func oneAppServesTheOtherServicesOfTheCompany() async throws {
        var gmail = SampleStates.gmail
        gmail.config.auth = .oauthClient(clientID: "1.apps.googleusercontent.com", scopes: [])
        let connections = SampleConnections([gmail], answer: .authorizing)
        let (model, drive) = try open("google-drive", connections)
        await settle(model, connections) { drive.phase == .waiting }
        #expect(connections.lent == [gmail.id] && connections.saved.map(\.secret) == [nil])
        #expect(connections.saved.map(\.config.auth) == [.oauthClient(clientID: "1.apps.googleusercontent.com", scopes: ["read"])])
        #expect(connections.saved.map(\.config.name) == ["Google Drive"])
        let (_, slack) = try open("slack", SampleConnections([gmail]))
        #expect(slack.lender == nil && slack.step == 0 && slack.next?.kind == .clientID)
    }

    @Test func anotherAccountHasTheAppOfTheFirst() async throws {
        let connections = SampleConnections(SampleStates.gmails, answer: .authorizing)
        let (model, setup) = try open("gmail", connections)
        await settle(model, connections) { setup.phase == .waiting }
        #expect(connections.lent == [SampleStates.gmails[0].id])
        #expect(connections.saved.map(\.config.name) == ["Gmail 2"] && connections.saved.first?.config.auth == SampleStates.gmails[0].config.auth)
        connections.set(.connected(toolCount: 1), for: connections.saved[0].id)
        await settle(model, connections) { setup.phase == .done }
    }

    /// The company refuses the account in the browser, and only the person sees it.
    @Test func anAccountThatDoesNotTakeTheAppGetsItsOwn() async throws {
        let connections = SampleConnections(SampleStates.gmails, answer: .authorizing)
        let (model, setup) = try open("gmail", connections)
        await settle(model, connections) { setup.phase == .waiting }
        setup.makeApp()
        #expect(setup.phase == .filling && setup.step == 0 && setup.next?.kind == .clientID)
        await settle(model, connections) { connections.currentStates().count == 2 }
        setup.paste = "1-a.apps.googleusercontent.com GOCSPX-0123456789abcdefgh"
        await settle(model, connections) { setup.phase == .waiting }
        #expect(connections.lent.count == 1 && connections.saved.last?.secret == "GOCSPX-0123456789abcdefgh")
    }

    @Test func givingUpOnAnotherAccountLeavesTheScreen() async throws {
        let connections = SampleConnections(SampleStates.gmails, answer: .failed(message: "x"))
        let (model, setup) = try open("gmail", connections)
        await settle(model, connections) { setup.phase == .failed("x") }
        model.goBack()
        #expect(model.page == .list)
        await model.finishSaving()
        #expect(connections.currentStates().map(\.id) == SampleStates.gmails.map(\.id))
    }

    /// An app that the company refused would be refused again.
    @Test func aRefusedAppIsNotLent() throws {
        var gmail = SampleStates.gmails[0]
        gmail.status = .failed(message: L("O serviço recusou o app. Confira o ID e o segredo.", "The service refused the app. Check the client ID and secret."))
        #expect(Trouble(L("Confira o ID e o segredo", "Check the client ID and secret")) == .key)
        let (_, setup) = try open("gmail", SampleConnections([gmail]))
        #expect(setup.lender == nil && setup.step == 0)
    }

    @Test func aNewKeyMayAllowMore() throws {
        let model = makeModel(SampleConnections([SampleStates.github]))
        model.edit(SampleStates.github)
        let setup = try #require(model.setup)
        // It goes on with its own way of signing in.
        #expect(setup.form.entry.signIn == .token && setup.otherWays.isEmpty)
        // The page with the choice comes first, and who has the key already goes past it.
        #expect(setup.step == 0 && setup.steps[0].choices.count == 2 && !setup.canGoBack)
        setup.advance(toEnd: true)
        #expect(setup.isAtTheEnd && setup.canGoBack)
    }

    @Test func aNewClientNeedsItsOwnSecret() async throws {
        var slack = SampleStates.slack
        slack.config.auth = .oauthClient(clientID: "111111.222222", scopes: ["read"])
        let connections = SampleConnections([slack])
        let model = makeModel(connections)
        model.edit(slack)
        let setup = try #require(model.setup)
        #expect(setup.isAtTheEnd && setup.next == nil)
        setup.paste = client.id
        #expect(!setup.isBusy && setup.next?.kind == .clientSecret)
        setup.paste = client.secret
        await settle(model, connections) { connections.saved.count == 1 }
        #expect(connections.saved.first?.id == slack.id && connections.saved.first?.secret == client.secret)
        model.goBack()
        #expect(model.page == .detail(slack.id))
    }
}

@Suite @MainActor struct CertificateDeskTests {
    private func question(_ name: String = "Obsidian") -> CertificateQuestion {
        CertificateQuestion(connectionName: name, address: "127.0.0.1:27124", fingerprint: "AA:BB", isChange: false)
    }

    private func shown(_ desk: CertificateDesk, _ question: CertificateQuestion) async {
        for _ in 0..<2_000 where desk.question != question { await Task.yield() }
        #expect(desk.question == question)
    }

    @Test func asksOneThingAtATime() async {
        let desk = CertificateDesk()
        let (first, second) = (question("A"), question("B"))
        let one = Task { await desk.ask(first) }
        await shown(desk, first)
        let two = Task { await desk.ask(second) }
        await Task.yield()
        #expect(desk.question == first)
        desk.answer(true, to: first.id)
        desk.answer(true, to: first.id)
        #expect(await one.value)
        await shown(desk, second)
        desk.answer(false, to: second.id)
        #expect(await two.value == false)
        #expect(desk.question == nil)
    }

    @Test func silenceAndCancellationAreANo() async {
        let desk = CertificateDesk(timeout: .milliseconds(5))
        #expect(await desk.ask(question()) == false)

        let patient = CertificateDesk()
        let cancelled = question()
        let task = Task { await patient.ask(cancelled) }
        await shown(patient, cancelled)
        task.cancel()
        #expect(await task.value == false)
        #expect(patient.question == nil)
    }

    @Test func breaksTheFingerprintIntoLines() {
        let long = (0..<32).map { String(format: "%02X", $0) }.joined(separator: ":")
        let lines = CertificateCard.lines(of: long).split(separator: "\n")
        #expect(lines.count == 4)
        #expect(lines.first == "00 01 02 03 04 05 06 07")
        #expect(CertificateCard.lines(of: "AA\u{202E}") == "AA\\u{202E}")
    }
}
