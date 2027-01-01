import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct ConnectionManagerTests {
    @Test func listsAndCallsTools() async throws {
        let service = FakeService([.fake("find.it", readOnly: true), .fake("write"), .fake("drop", destructive: true)]) { params in
            if params.name == "write" { return .init(content: [.text("no room")], isError: true) }
            if params.name == "drop" { throw MCPError.invalidParams("which one?") }
            return .init(content: [.text("found \(params.arguments?["q"]?.stringValue ?? "")")], structuredContent: ["n": 1])
        }
        let config = ConnectionConfig.custom(policies: ["find.it": .allow])
        let harness = Harness([config], opener: .fake(service))
        await harness.manager.connect(id: config.id)
        let tools = await harness.manager.tools()
        #expect(tools.map(\.name) == ["acme_find_it", "acme_write", "acme_drop"])
        #expect(tools.map(\.access) == [.read, .write, .destructive])
        #expect(tools[0].origin == .connection(id: config.id, toolName: "find.it"))
        #expect(tools[0].title == "Find it")

        let found = try await harness.manager.call(ToolCall(id: "1", name: "acme_find_it", arguments: ["q": "x"]))
        #expect(found == ToolResult(callID: "1", content: [.text("found x")], structured: ["n": 1], meta: found.meta))
        let failed = try await harness.manager.call(ToolCall(id: "2", name: "acme_write", arguments: .null))
        #expect(failed.isError && failed.text == "no room")
        let refused = try await harness.manager.call(ToolCall(id: "3", name: "acme_drop", arguments: [:]))
        #expect(refused.isError && refused.text.contains("which one?"))
        let unknown = try await harness.manager.call(ToolCall(id: "4", name: "acme_other", arguments: [:]))
        #expect(unknown.isError)
        let odd = try await harness.manager.call(ToolCall(id: "5", name: "acme_find_it", arguments: [1]))
        #expect(odd.isError)
        await harness.manager.stop()
        #expect(await harness.manager.tools().isEmpty)
    }

    @Test func followsListChanges() async throws {
        let service = FakeService([.fake("one")])
        let config = ConnectionConfig.custom()
        let harness = Harness([config], opener: .fake(service))
        await harness.manager.connect(id: config.id)
        try await service.change([.fake("one"), .fake("two")])
        let state = await harness.wait { $0.status == .connected(toolCount: 2) }
        #expect(state?.tools.map(\.name) == ["acme_one", "acme_two"])
        await harness.manager.stop()
    }

    @Test func namesNeverClash() async throws {
        let service = FakeService([.fake("a.b"), .fake("a_b"), .fake("native")])
        let (first, second) = (ConnectionConfig.custom(), ConnectionConfig.custom())
        let harness = Harness([first, second], opener: .fake(service), reserved: ["acme_native"])
        await harness.manager.connect(id: second.id)
        let alone = await harness.manager.tools().map(\.name)
        await harness.manager.connect(id: first.id)
        let names = await harness.manager.tools().map(\.name)
        #expect(names.count == 6 && Set(names).count == 6)
        #expect(names[0] == "acme_a_b" && names[1].hasPrefix("acme_a_b_") && names[2].hasPrefix("acme_native_"))
        // Connecting the first one did not rename the tools of the second.
        #expect(Array(names[3...]) == alone)
        await harness.manager.stop()
    }

    @Test func policiesApplyWithoutReconnecting() async throws {
        let service = FakeService([.fake("one", readOnly: true), .fake("two")])
        var config = ConnectionConfig.custom()
        let harness = Harness([config], opener: .fake(service))
        await harness.manager.connect(id: config.id)
        config.policies = ["one": .allow, "two": .block]
        try await harness.manager.save(config, secret: nil)
        #expect(await harness.manager.tools().map(\.access) == [.read])
        let shown = await harness.manager.currentStates()[0].tools
        #expect(shown.map(\.declaredAccess) == [.read, .write])
        config.toolKey = "acme"
        #expect(await harness.repository.saved == [config])
        #expect(await service.links == 1)
        let blocked = try await harness.manager.call(ToolCall(id: "1", name: "acme_two", arguments: [:]))
        #expect(blocked.isError)
        await harness.manager.stop()
    }

    @Test func anAllowedToolStillSaysThatItWrites() async throws {
        let service = FakeService([.fake("post"), .fake("look", readOnly: true)])
        let config = ConnectionConfig.custom(policies: ["post": .allow, "look": .ask])
        let harness = Harness([config], opener: .fake(service))
        await harness.manager.connect(id: config.id)
        // Answers during a meeting only get what reads: what others say there must not reach a tool that posts.
        #expect(await harness.manager.tools().map(\.access) == [.write, .write])
        #expect(await harness.manager.tools().map(\.declaredAccess) == [.write, .read])
        // A view may call it without asking, as the person decided.
        _ = try await harness.manager.callFromApp(tool: "post", arguments: [:], connectionID: config.id)
        #expect(harness.approvals.asked.withLock { $0.isEmpty })
        await harness.manager.stop()
    }

    @Test func reconnectsAndGivesUp() async throws {
        let service = FakeService([.fake("one")])
        let config = ConnectionConfig.custom()
        let harness = Harness([config], opener: .fake(service), attempts: 3)
        try await harness.manager.start()
        #expect(await harness.wait { $0.status.isConnected } != nil)
        await service.failNext([URLError(.timedOut), URLError(.timedOut)])
        await service.drop()
        #expect(await harness.wait { !$0.status.isConnected } != nil)
        #expect(await harness.wait { $0.status.isConnected } != nil)
        #expect(await service.links == 4)

        await service.failNext(Array(repeating: URLError(.cannotConnectToHost), count: 9))
        await service.drop()
        #expect(await harness.wait { $0.status.failure != nil } != nil)
        #expect(await harness.manager.tools().isEmpty)

        // The button tries once and shows the error.
        let before = await service.links
        await harness.manager.connect(id: config.id)
        #expect(await harness.manager.currentStates()[0].status.failure != nil)
        #expect(await service.links == before + 1)
        await service.failNext([])
        await harness.manager.connect(id: config.id)
        #expect(await harness.manager.currentStates()[0].status.isConnected)
        await harness.manager.stop()
    }

    @Test func startTriesFiveTimes() async throws {
        let service = FakeService([])
        await service.failNext(Array(repeating: URLError(.timedOut), count: 20))
        let harness = Harness([.custom()], opener: .fake(service))
        try await harness.manager.start()
        #expect(await harness.wait { $0.status.failure != nil } != nil)
        #expect(await service.links == 5)

        await service.failNext([])
        await harness.manager.retryFailed()
        #expect(await harness.wait { $0.status.isConnected } != nil)
        await harness.manager.retryFailed()
        #expect(await service.links == 6)
        await harness.manager.stop()
    }

    /// Trying again by itself is of no use, and asking for a new sign-in would be wrong.
    @Test func itWaitsForTheKeychain() async throws {
        let service = FakeService([.fake("one")]), isOpen = MutexBox(false)
        let harness = Harness([.custom()], opener: .fake(service), keychain: Keychain(isOpen: isOpen))
        try await harness.manager.start()
        let state = await harness.wait { $0.status.failure != nil }
        #expect(state?.status.failure == SecretsClosed().localizedDescription)
        #expect(await service.links == 0)
        isOpen.withLock { $0 = true }
        await harness.manager.retryFailed()
        #expect(await harness.wait { $0.status.isConnected } != nil)
        await harness.manager.stop()
    }

    private struct Keychain: SecretStore {
        let isOpen: MutexBox<Bool>
        func secret(for key: String) throws -> String? {
            guard isOpen.withLock({ $0 }) else { throw SecretsClosed() }
            return nil
        }
        func setSecret(_ value: String?, for key: String) throws {}
    }

    @Test func skipsDisabledConnectionsAndHopelessErrors() async throws {
        let service = FakeService([.fake("one")])
        var off = ConnectionConfig.custom("Off")
        off.isEnabled = false
        let on = ConnectionConfig.custom("On")
        await service.failNext([ConnectionError.commandNotFound("npx")])
        let harness = Harness([off, on], opener: .fake(service))
        try await harness.manager.start()
        let failed = await harness.wait(on.id) { $0.status.failure != nil }
        #expect(failed?.status.failure?.contains("npx") == true)
        #expect(await service.links == 1)
        #expect(await harness.manager.currentStates()[0].status == .disconnected)

        off.isEnabled = true
        try await harness.manager.save(off, secret: nil)
        #expect(await harness.wait(off.id) { $0.status.isConnected } != nil)
        off.isEnabled = false
        try await harness.manager.save(off, secret: nil)
        #expect(await harness.manager.currentStates()[0].status == .disconnected)
        await harness.manager.stop()
    }

    @Test func environmentStaysInTheKeychain() async throws {
        let seen = MutexBox<[[String: String]]>([])
        let service = FakeService([])
        let opener = LinkOpener { request in
            seen.withLock { $0.append(request.environment) }
            return try await service.link()
        }
        var config = ConnectionConfig(name: "Local", transport: .stdio(command: "x", arguments: [], environment: ["KEY": "s3cret", "A": "1"]))
        let harness = Harness(opener: opener)
        try await harness.manager.save(config, secret: nil)
        #expect(await harness.wait { $0.status.isConnected } != nil)
        let saved = await harness.repository.saved[0]
        #expect(!String(describing: saved).contains("s3cret"))
        #expect(await !String(describing: harness.manager.currentStates()).contains("s3cret"))

        config = saved
        config.transport = .stdio(command: "x", arguments: ["-v"], environment: ["KEY": ConnectionManager.hiddenValue, "B": "2"])
        try await harness.manager.save(config, secret: nil)
        #expect(await harness.wait { $0.config.transport == ConnectionTransport.stdio(command: "x", arguments: ["-v"], environment: ["KEY": ConnectionManager.hiddenValue, "B": ConnectionManager.hiddenValue]) && $0.status.isConnected } != nil)
        #expect(seen.withLock { $0 } == [["KEY": "s3cret", "A": "1"], ["KEY": "s3cret", "B": "2"]])

        try await harness.manager.remove(id: config.id)
        #expect(await harness.repository.saved.isEmpty)
        #expect(await harness.manager.currentStates().isEmpty)
        #expect(harness.secrets.secret(for: SecretKey.environment(config.id)) == nil)
    }

    /// With the row gone, nobody could try again and the key would stay behind.
    @Test func aConnectionStaysUntilItsSecretsAreGone() async throws {
        final class LockedSecrets: SecretStore {
            let isLocked = MutexBox(true)
            private let values = InMemorySecretStore()
            func secret(for key: String) -> String? { values.secret(for: key) }
            func setSecret(_ value: String?, for key: String) throws {
                if value == nil, isLocked.withLock({ $0 }) { throw CocoaError(.fileWriteNoPermission) }
                values.setSecret(value, for: key)
            }
        }
        var config = ConnectionConfig.custom()
        (config.auth, config.isEnabled) = (.header(name: "X-Api-Key", prefix: ""), false)
        let repository = MemoryConnections(), secrets = LockedSecrets()
        let manager = ConnectionManager(
            repository: repository, secrets: secrets, approvals: Approvals(.deny), confirmCertificate: { _ in false }, openURL: { _ in }
        )
        try await manager.save(config, secret: "k")
        await #expect(throws: CocoaError.self) { try await manager.remove(id: config.id) }
        #expect(await repository.saved.map(\.id) == [config.id])
        #expect(await manager.currentStates().map(\.id) == [config.id])

        secrets.isLocked.withLock { $0 = false }
        try await manager.remove(id: config.id)
        #expect(await repository.saved.isEmpty)
        #expect(await manager.currentStates().isEmpty)
        #expect(secrets.secret(for: SecretKey.secret(config.id)) == nil)
    }

    @Test func aPermissionEndsWithItsConnection() async throws {
        let first = ConnectionConfig.custom("Chat")
        let harness = Harness([first], opener: .fake(FakeService([.fake("send")])))
        await harness.manager.connect(id: first.id)
        try await harness.manager.setPolicy(.allow, for: "send", of: first.id)
        #expect(await harness.repository.saved.first?.policies == ["send": .allow])
        #expect(await harness.manager.currentStates().first?.allowedTools.map(\.title) == ["Send"])
        try await harness.manager.remove(id: first.id)

        let second = ConnectionConfig.custom("Chat")
        try await harness.manager.save(second, secret: nil)
        #expect(await harness.wait(second.id) { $0.status.isConnected } != nil)
        // Not the names of the first one either, which an old conversation may still use.
        #expect(await harness.manager.tools().map(\.name) == ["chat-2_send"])
        #expect(await harness.manager.currentStates().first?.allowedTools.isEmpty == true)
        await harness.manager.stop()
    }

    @Test func aLateRefreshDoesNotUndoASignOut() async throws {
        let (token, resource) = (OAuthAccessToken(value: "t"), URL(string: "https://mcp.acme.test/mcp")!)
        for isRemoved in [false, true] {
            let service = FakeService([])
            let given = MutexBox<[any OAuthTokenStorage]>([])
            var config = ConnectionConfig.custom()
            config.auth = .oauth
            let harness = Harness([config], opener: LinkOpener { request in
                given.withLock { $0.append(request.tokens) }
                return try await service.link()
            })
            await harness.manager.connect(id: config.id)
            let tokens = try #require(given.withLock { $0.first })
            try await tokens.save(token, for: resource)
            #expect(harness.secrets.secret(for: SecretKey.tokens(config.id)) != nil)

            (config.auth, config.isEnabled) = (.none, false)
            if isRemoved { try await harness.manager.remove(id: config.id) } else { try await harness.manager.save(config, secret: nil) }
            // The answer to a refresh sent before.
            try await tokens.save(token, for: resource)
            #expect(harness.secrets.secret(for: SecretKey.tokens(config.id)) == nil)
        }
    }

    @Test func confirmsLocalCertificates() async throws {
        let url = URL(string: "https://127.0.0.1:27124/mcp/")!
        let config = ConnectionConfig.service("obsidian")
        let (one, two) = (String(repeating: "1a", count: 32), String(repeating: "2b", count: 32))
        let harness = Harness([config], opener: .fake(FakeService([])))
        _ = await harness.manager.currentStates()
        await #expect(throws: ConnectionError.certificateNotTrusted) {
            try await harness.manager.confirm(one, for: config.id, at: url, isInteractive: false)
        }
        #expect(try await harness.manager.confirm(one, for: config.id, at: url, isInteractive: true) == one)
        #expect(try await harness.manager.confirm(one, for: config.id, at: url, isInteractive: false) == one)
        await #expect(throws: ConnectionError.certificateNotTrusted) {
            try await harness.manager.confirm(two, for: config.id, at: url, isInteractive: false)
        }
        await #expect(throws: ConnectionError.certificateNotTrusted) {
            try await harness.manager.confirm(two, for: config.id, at: URL(string: "https://other.test")!, isInteractive: true)
        }
        let refusing = Harness([config], opener: .fake(FakeService([])), accepts: false)
        _ = await refusing.manager.currentStates()
        await #expect(throws: ConnectionError.certificateNotTrusted) {
            try await refusing.manager.confirm(one, for: config.id, at: url, isInteractive: true)
        }
        #expect(refusing.secrets.secret(for: SecretKey.certificate(config.id)) == nil)
    }

    // MARK: MCP Apps

    private func appService() throws -> FakeService {
        let view = try UIResource(
            uri: "ui://acme/view", name: "view", html: "<p>hi</p>",
            ui: UIResourceMetadata(csp: [.connect(["https://api.acme.test"])], prefersBorder: false)
        )
        var shown = Tool.fake("show", readOnly: true)
        shown.ui = UIToolMetadata(resourceURI: view.uri)
        var hidden = Tool.fake("refresh")
        hidden.ui = UIToolMetadata(resourceURI: view.uri, visibility: [.app])
        var modelOnly = Tool.fake("private", readOnly: true)
        modelOnly.ui = UIToolMetadata(resourceURI: view.uri, visibility: [.model])
        return FakeService([shown, hidden, modelOnly, .fake("erase", destructive: true)], views: [view])
    }

    @Test func servesViews() async throws {
        let config = ConnectionConfig.custom()
        let harness = Harness([config], opener: .fake(try appService()))
        await harness.manager.connect(id: config.id)
        let tools = await harness.manager.tools()
        #expect(tools.map(\.name) == ["acme_show", "acme_private", "acme_erase"])
        #expect(tools[0].appResourceURI == "ui://acme/view")
        let page = try await harness.manager.appResource(uri: "ui://acme/view", connectionID: config.id)
        #expect(page == AppResource(html: "<p>hi</p>", connectDomains: ["https://api.acme.test"], prefersBorder: false))
        await #expect(throws: (any Error).self) { try await harness.manager.appResource(uri: "file:///etc/passwd", connectionID: config.id) }

        let call = ToolCall(id: "1", name: "acme_show", arguments: ["a": 1])
        let result = try await harness.manager.call(call)
        let widget = harness.manager.widget(for: call, tool: tools[0], result: result)
        #expect(widget?.content == .app(connectionID: config.id, resourceURI: "ui://acme/view", input: ["a": 1], result: result))
        await harness.manager.stop()
    }

    @Test func viewsAskBeforeWriting() async throws {
        let config = ConnectionConfig.custom()
        let denied = Harness([config], opener: .fake(try appService()), approval: .deny)
        await denied.manager.connect(id: config.id)
        let refused = try await denied.manager.callFromApp(tool: "refresh", arguments: [:], connectionID: config.id)
        #expect(refused.isError && denied.approvals.asked.withLock { $0.count } == 1)
        #expect(denied.approvals.asked.withLock { $0[0].destination } == "Acme")
        await #expect(throws: ConnectionError.toolUnavailable("private")) {
            try await denied.manager.callFromApp(tool: "private", arguments: [:], connectionID: config.id)
        }
        await #expect(throws: ConnectionError.toolUnavailable("nothing")) {
            try await denied.manager.callFromApp(tool: "nothing", arguments: [:], connectionID: config.id)
        }
        await denied.manager.stop()

        let always = Harness([config], opener: .fake(try appService()), approval: .allowAlways)
        await always.manager.connect(id: config.id)
        for tool in ["refresh", "refresh", "erase", "erase"] {
            let result = try await always.manager.callFromApp(tool: tool, arguments: [:], connectionID: config.id)
            #expect(result.text == "ran \(tool)")
        }
        // "Always" holds for a write, never for what destroys.
        #expect(always.approvals.asked.withLock { $0.map(\.tool.name) } == ["acme_refresh", "acme_erase", "acme_erase"])
        #expect(await always.repository.saved[0].policies == ["refresh": .allow])
        await always.manager.stop()
    }

    @Test func cancelledCallsThrow() async throws {
        let started = Once()
        let service = FakeService([.fake("slow")]) { _ in
            started.happen()
            try await Task.sleep(for: .seconds(30))
            return .init()
        }
        let config = ConnectionConfig.custom()
        let harness = Harness([config], opener: .fake(service))
        await harness.manager.connect(id: config.id)
        let task = Task { [manager = harness.manager] in try await manager.call(ToolCall(id: "1", name: "acme_slow", arguments: [:])) }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(await harness.manager.currentStates()[0].status.isConnected)
        await harness.manager.stop()
    }
}
