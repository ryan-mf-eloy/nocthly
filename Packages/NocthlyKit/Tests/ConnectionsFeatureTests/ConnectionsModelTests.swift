import Foundation
import NocthlyCore
import NocthlyDemo
import Testing

@testable import ConnectionsFeature

@Suite @MainActor struct ConnectionsModelTests {
    private func model(_ connections: SampleConnections) -> ConnectionsModel {
        var services = AppServices.demo()
        services.connections = connections
        let model = ConnectionsModel(services: services, notch: NotchModel(), settings: SettingsStore(fileURL: nil))
        model.apply(connections.currentStates())
        return model
    }

    /// Lets the tasks the model started run, and gives it the news as the screen would.
    private func settle(_ model: ConnectionsModel, _ connections: SampleConnections, until done: () -> Bool) async {
        for _ in 0..<2_000 where !done() {
            await Task.yield()
            model.apply(connections.currentStates())
        }
        #expect(done())
    }

    // MARK: Following

    @Test func followsTheStatesWhileOnScreen() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = model(SampleConnections(isSilent: true))
        #expect(model.states?.isEmpty == true)
        let onScreen = self.model(connections)
        let watching = Task { await onScreen.watch() }
        connections.set(.failed(message: "x"), for: SampleStates.notion.id)
        for _ in 0..<2_000 where onScreen.states?.first?.status != .failed(message: "x") { await Task.yield() }
        #expect(onScreen.states?.first?.status == .failed(message: "x"))
        watching.cancel()
        await watching.value
    }

    @Test func offersOnlyWhatIsNotConnected() {
        let model = model(SampleConnections([SampleStates.notion, SampleStates.files]))
        #expect(!model.offered.map(\.id).contains("notion"))
        #expect(model.offered.count == SampleCatalog.entries.count - 1)
    }

    @Test func aBorrowedNameIsNotTheService() {
        var state = SampleStates.notion
        state.config.transport = SampleCatalog.entry("linear").transport
        #expect(model(SampleConnections([state])).service(of: state.config) == nil)
    }

    @Test func leavesTheDetailOfAConnectionThatIsGone() {
        let model = model(SampleConnections([SampleStates.notion]))
        model.go(to: .detail(SampleStates.notion.id))
        model.apply([])
        #expect(model.page == .list)
        #expect(!model.goBack())
    }

    // MARK: Services

    @Test func oneClickConnectsAndShowsTheResult() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = model(connections)
        model.open(SampleCatalog.entry("notion"))
        let setup = try #require(model.setup)
        #expect(setup.isBusy)
        await settle(model, connections) { setup.phase == .waiting }
        let id = try #require(setup.connectionID)
        connections.set(.connected(toolCount: 3), for: id)
        await settle(model, connections) { model.page == .detail(id) }
        #expect(model.toast != nil)
        model.pageLeft()
        #expect(model.setup == nil)
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = model(connections)
        model.open(SampleCatalog.entry("notion"))
        await settle(model, connections) { model.setup?.phase == .waiting }
        model.cancelSetup()
        #expect(model.page == .list)
        await settle(model, connections) { connections.currentStates().isEmpty }
    }

    @Test func leavingWhileTheBrowserIsOpenLetsItFinish() async throws {
        let connections = SampleConnections(answer: .authorizing)
        let model = model(connections)
        model.open(SampleCatalog.entry("notion"))
        await settle(model, connections) { model.setup?.phase == .waiting }
        model.goBack()
        model.pageLeft()
        connections.set(.connected(toolCount: 1), for: try #require(connections.currentStates().first).id)
        model.apply(connections.currentStates())
        #expect(model.page == .list)
        #expect(model.states?.count == 1)
    }

    @Test func aSecondTryChangesTheSameConnection() async throws {
        let connections = SampleConnections(answer: .failed(message: "refused"))
        let model = model(connections)
        model.open(SampleCatalog.entry("github"))
        model.setup?.submit()
        #expect(model.setup?.isBusy == false)
        let input = try #require(SampleCatalog.entry("github").inputs.first)
        #expect(model.setup?.problem(input) != nil)

        for token in ["one", "two"] {
            model.setup?.form[.token] = token
            model.setup?.submit()
            await settle(model, connections) { model.setup?.phase == .failed("refused") }
        }
        #expect(connections.currentStates().count == 1)
        #expect(connections.saved.map(\.secret) == ["one", "two"])
        model.goBack()
        await settle(model, connections) { connections.currentStates().isEmpty }
    }

    // MARK: Custom servers

    @Test func aCommandIsNotSavedBeforeItWasSeen() async throws {
        let connections = SampleConnections()
        let model = model(connections)
        model.openCustom(.command)
        model.custom.command = "npx -y server"
        model.submitCustom()
        #expect(model.page == .review)
        #expect(model.commands.map(\.config.transport.commandLine) == ["npx -y server"])
        #expect(connections.saved.isEmpty)

        model.goBack()
        model.pageLeft()
        #expect(model.page == .custom(connection: nil))
        #expect(model.custom.command == "npx -y server")
        #expect(connections.saved.isEmpty)

        model.submitCustom()
        model.confirmCommands()
        await settle(model, connections) { !connections.saved.isEmpty && model.page != .review }
        #expect(model.page == .detail(try #require(connections.saved.first).id))
    }

    @Test func aChangedCommandIsShownAgainAndANewNameIsNot() async {
        let connections = SampleConnections([SampleStates.files])
        let model = model(connections)
        model.edit(SampleStates.files)
        model.custom.name = "Outro nome"
        model.submitCustom()
        #expect(model.page != .review)
        await settle(model, connections) { model.page == .detail(SampleStates.files.id) }
        #expect(model.states?.first?.config.name == "Outro nome")

        model.edit(SampleStates.files)
        model.custom.variables[0].value = "debug"
        model.submitCustom()
        #expect(model.page == .review)
    }

    @Test func aFailureKeepsWhatWasTyped() async {
        let connections = SampleConnections(refusal: "sem espaço")
        let model = model(connections)
        model.openCustom()
        model.custom.address = "https://mcp.example.com/mcp"
        model.submitCustom()
        await settle(model, connections) { model.customFailure == "sem espaço" }
        #expect(model.page == .custom(connection: nil))
        #expect(model.custom.address == "https://mcp.example.com/mcp")
        #expect(!model.isSaving)
    }

    @Test func nothingTypedStaysAfterLeaving() {
        let model = model(SampleConnections())
        model.openCustom()
        model.custom.key = "secret"
        model.goBack()
        model.pageLeft()
        #expect(model.custom == CustomServerForm())
    }

    // MARK: Import

    @Test func importsOnlyWhatWasChosen() async {
        let connections = SampleConnections(found: SampleStates.found)
        let model = model(connections)
        model.openImport()
        model.importText = "nada"
        model.readImport()
        #expect(model.importFailure != nil)
        #expect(model.importReview == nil)

        model.importText = "{}"
        model.readImport()
        model.importReview?.toggle(SampleStates.uuid(20))
        model.submitImport()
        #expect(model.page == .review)
        model.confirmCommands()
        await settle(model, connections) { model.page == .list }
        #expect(connections.saved.map(\.config.name) == ["Postgres", "Sentry"])
    }

    @Test func backFromTheReviewKeepsTheText() {
        let model = model(SampleConnections(found: SampleStates.found))
        model.openImport()
        model.importText = "{}"
        model.readImport()
        model.goBack()
        #expect(model.importReview == nil)
        #expect(model.page == .importing)
        #expect(model.importText == "{}")
    }

    // MARK: Changes

    @Test func aChangeShowsAtOnceAndIsSaved() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = model(connections)
        let id = SampleStates.notion.id
        model[isEnabled: id] = false
        model.rename(id, to: "  Casa ")
        model.rename(id, to: " ")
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
        let model = model(connections)
        model[isEnabled: SampleStates.notion.id] = false
        await model.finishSaving()
        #expect(model.states?.first?.config.isEnabled == true)
        #expect(model.toast != nil)
    }

    @Test func signingOutForgetsTheAccount() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = model(connections)
        model.ask(.signOut)
        #expect(model.isAsking)
        model.confirm(SampleStates.notion.id)
        await model.finishSaving()
        #expect(connections.saved.map(\.config.auth) == [.none, .oauth])
        #expect(connections.saved.allSatisfy { !$0.config.isEnabled })
    }

    @Test func forgettingAKeyErasesIt() async {
        let connections = SampleConnections([SampleStates.github])
        let model = model(connections)
        model.signOut(SampleStates.github.id)
        await model.finishSaving()
        #expect(connections.saved.map(\.secret) == [""])
        #expect(model.states?.first?.config.isEnabled == false)
    }

    @Test func removingTakesTheAlwaysWithIt() async {
        let connections = SampleConnections([SampleStates.files, SampleStates.notion])
        let model = model(connections)
        for state in [SampleStates.files, SampleStates.notion] {
            model.choose(.allow, for: state.tools.filter { $0.access == .write }.suffix(1), in: state.id)
        }
        #expect(model.allowedTools.map(\.connection?.id) == [SampleStates.files.id, SampleStates.notion.id])
        model.go(to: .detail(SampleStates.files.id))
        model.ask(.remove)
        model.confirm(SampleStates.files.id)
        await model.finishSaving()
        #expect(model.page == .list)
        #expect(connections.currentStates().map(\.id) == [SampleStates.notion.id])
        #expect(model.allowedTools.map(\.connection?.id) == [SampleStates.notion.id])
    }

    // MARK: Tools

    @Test func choosingForAGroupSavesOnce() async {
        let connections = SampleConnections([SampleStates.notion])
        let model = model(connections)
        let writes = ToolPolicies.groups(SampleStates.notion.tools).first { $0.access == .write }?.tools ?? []
        model.choose(.block, for: writes, in: SampleStates.notion.id)
        await model.finishSaving()
        #expect(connections.saved.count == 1)
        #expect(connections.saved.first?.config.policies.count == 5)
    }

    @Test func alwaysAllowedCanBeTakenBack() async {
        let connections = SampleConnections(SampleStates.allowing)
        let model = model(connections)
        model.settings.settings.ai.alwaysAllowedTools = ["notes_create"]
        #expect(model.allowedTools.map(\.connection?.id) == [nil, SampleStates.notion.id, SampleStates.files.id])
        for tool in model.allowedTools.dropFirst() { model.stopAllowing(tool.id) }
        #expect(model.allowedTools.map(\.id) == ["notes_create"])
        #expect(model.toast != nil)
        await model.finishSaving()
        #expect(connections.saved.map(\.config.policies).allSatisfy { !$0.values.contains(.allow) })
        model.stopAllowing("notes_create")
        #expect(model.settings.settings.ai.alwaysAllowedTools.isEmpty)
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
