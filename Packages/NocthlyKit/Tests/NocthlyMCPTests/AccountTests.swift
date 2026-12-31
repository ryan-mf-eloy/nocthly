import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A service where each connection signs in to the account the test chose for it.
private final class Accounts: Sendable {
    let service: FakeService
    /// What the page that says whose account it is answers, by connection.
    let pages = MutexBox<[UUID: String]>([:])
    let asked = MutexBox<[URL]>([])
    /// How many more times it does not answer.
    let silences = MutexBox(0)
    /// What `get_me` answers.
    let who: MutexBox<String>

    init(_ tools: [Tool] = [.fake("search_threads", readOnly: true), .fake("send")]) {
        let who = MutexBox("ana-dev")
        self.who = who
        service = FakeService(tools) { call in
            .init(content: [.text(call.name == "get_me" ? "{\"login\":\"\(who.withLock { $0 })\"}" : "ran \(call.name)")])
        }
    }

    func sign(_ config: ConnectionConfig, in address: String?) {
        pages.withLock { $0[config.id] = address.map { "{\"emailAddress\":\"\($0)\"}" } }
    }

    var opener: LinkOpener {
        LinkOpener { [self] request in
            var link = try await service.link()
            link.read = { [self] page in
                asked.withLock { $0.append(page) }
                let isSilent = silences.withLock { count in
                    count -= 1
                    return count >= 0
                }
                if isSilent { throw URLError(.timedOut) }
                return Data((pages.withLock { $0[request.config.id] } ?? "nothing").utf8)
            }
            return link
        }
    }
}

extension ConnectionConfig {
    fileprivate static func gmail(_ client: String = "mine", name: String = "Gmail") -> ConnectionConfig {
        var config = service("gmail")
        config.name = name
        config.auth = .oauthClient(clientID: client, scopes: ["mail"])
        return config
    }
}

extension Harness {
    /// Adds a connection as the screen does, and waits for its account to be connected or refused.
    fileprivate func add(_ config: ConnectionConfig, secret: String? = nil) async throws {
        try await manager.save(config, secret: secret)
        await wait(config.id) { $0.status.isConnected || $0.status.failure != nil }
    }

    fileprivate func names() async -> [String] { await manager.tools().map(\.name).sorted() }

    /// What the next launch of the app finds.
    fileprivate func relaunched(_ opener: LinkOpener) async throws -> Harness {
        await manager.stop()
        let next = Harness(opener: opener, repository: repository, secrets: secrets)
        try await next.manager.start()
        for config in await repository.saved { await next.wait(config.id) { $0.status.isConnected } }
        return next
    }
}

@Suite struct AccountTests {
    // MARK: Whose it is

    @Test func theAccountIsKnownAsSoonAsItIsConnected() async throws {
        let accounts = Accounts(), config = ConnectionConfig.gmail()
        accounts.sign(config, in: "ana@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.manager.save(config, secret: "shh")
        let state = await harness.wait { $0.status.isConnected }
        #expect(state?.config.account == "ana@acme.test")
        #expect(await harness.repository.saved.map(\.account) == ["ana@acme.test"])
        #expect(accounts.asked.withLock { $0.map(\.host) } == ["gmail.googleapis.com"])

        // The screen saves what it had when it was drawn, and does not know better.
        var renamed = config
        renamed.name = "Trabalho"
        try await harness.manager.save(renamed, secret: nil)
        #expect(await harness.repository.saved.map(\.account) == ["ana@acme.test"])
        #expect(await harness.repository.saved.map(\.toolKey) == ["gmail"])
        await harness.manager.stop()
    }

    @Test func aToolOfTheServerSaysIt() async throws {
        let accounts = Accounts([.fake("get_me", readOnly: true)])
        let harness = Harness(opener: accounts.opener)
        try await harness.add(.service("github"), secret: "key")
        #expect(await harness.repository.saved.first?.account == "ana-dev")

        // One that the person blocked is not used behind their back.
        var blocked = ConnectionConfig.service("github")
        blocked.policies = ["get_me": .block]
        try await harness.add(blocked, secret: "another")
        #expect(await harness.repository.saved.last?.account == nil)
        await harness.manager.stop()
    }

    /// The same tool finds anybody at GitLab, so it has to be asked about the person.
    @Test func gitLabIsAskedWhoIsSignedIn() async throws {
        let service = FakeService([.fake("get_user", readOnly: true)]) { call in
            let isMe = call.arguments?["me"] == .bool(true)
            return .init(content: [.text(isMe ? #"{"id":7,"username":"ana-dev"}"# : "{}")], isError: !isMe)
        }
        let harness = Harness(opener: .fake(service))
        try await harness.add(.service("gitlab"))
        #expect(await harness.wait { $0.config.account == "ana-dev" } != nil)
        await harness.manager.stop()
    }

    @Test func aServiceThatDoesNotSayStillConnects() async throws {
        let accounts = Accounts()
        let harness = Harness(opener: accounts.opener)
        try await harness.add(.gmail())
        #expect(await harness.manager.currentStates().first?.status.isConnected == true)
        #expect(await harness.repository.saved.first?.account == nil)

        // Whoever only borrows the name is not asked, nor given the sign-in.
        accounts.asked.withLock { $0 = [] }
        var other = ConnectionConfig.gmail()
        other.transport = .http(url: URL(string: "https://mail.acme.test/mcp")!)
        try await harness.add(other)
        #expect(accounts.asked.withLock { $0.isEmpty })
        await harness.manager.stop()
    }

    /// Nobody has to sign in again after the update.
    @Test func aConnectionFromBeforeLearnsItsAccount() async throws {
        let accounts = Accounts(), config = ConnectionConfig.gmail()
        accounts.sign(config, in: "ana@acme.test")
        let harness = Harness([config], opener: accounts.opener)
        try await harness.manager.start()
        #expect(await harness.wait { $0.status.isConnected && $0.config.account == "ana@acme.test" } != nil)
        await harness.manager.stop()
    }

    @Test(arguments: [
        ("gmail", #"{"emailAddress":"ana@acme.test","messagesTotal":3}"#, "ana@acme.test"),
        ("google-calendar", #"{"kind":"calendar#calendarListEntry","id":"ana@acme.test"}"#, "ana@acme.test"),
        ("google-drive", #"{"user":{"emailAddress":"ana@acme.test"}}"#, "ana@acme.test"),
        ("slack", #"{"ok":true,"team":"Acme","user":"ana"}"#, "ana · Acme"),
        ("slack", #"{"ok":false,"error":"invalid_auth"}"#, nil),
        ("notion", #"{"workspace":{"id":"1","name":"Acme"},"user":{"type":"person","name":"Ana","email":"ana@acme.test"}}"#, "ana@acme.test · Acme"),
        ("gitlab", #"{"id":7,"username":"ana-dev","name":"Ana","state":"active","web_url":"https://gitlab.com/ana-dev"}"#, "ana-dev"),
        ("superhuman", #"{"sub":"user_1","email":"ana@acme.test","email_verified":true}"#, "ana@acme.test"),
        ("posthog", #"{"sub":"1","email":"ana@acme.test","name":"Ana"}"#, "ana@acme.test"),
        ("vidiq", #"{"authenticatedAs":"ana@acme.test","channels":[]}"#, "ana@acme.test"),
        ("granola", "<account><email>ana@acme.test</email></account>", "ana@acme.test"),
        ("todoist", #"{"type":"user_info","fullName":"Ana","email":"ana@acme.test"}"#, "ana@acme.test"),
        ("sentry", #"{"user":{"id":"1","name":null,"email":"ana@acme.test"},"sessionConstraints":null}"#, "ana@acme.test"),
        ("github", "{\"login\":\"ana\\u202e\\n  dev\"}", "ana dev"),
        ("github", "no idea", nil),
    ] as [(String, String, String?)])
    func readsTheAnswer(service: String, answer: String, account: String?) throws {
        let lookup = try #require(AccountLookup.of(.service(service)))
        #expect(lookup.account(in: answer) == account)
    }

    @Test func theTokenGoesNowhereElse() async throws {
        let host = "who-\(UUID().uuidString.lowercased()).test"
        let seen = MutexBox<[String?]>([])
        StubProtocol.services.withLock {
            $0[host] = { request in
                seen.withLock { $0.append(request.headers["Authorization"]) }
                return request.url.path == "/away" ? .status(302, headers: ["Location": "https://\(host)/me"]) : .json(["id": "ana@acme.test"])
            }
        }
        defer { StubProtocol.services.withLock { $0[host] = nil } }
        let config = ConnectionConfig.gmail()
        guard case .http(let url) = config.transport else { return }
        let tokens = SecretTokenStorage(secrets: InMemorySecretStore(), connectionID: config.id)
        try await tokens.save(OAuthAccessToken(value: "tok", tokenType: .bearer, expiresAt: nil, scopes: [], authorizationServer: nil), for: url)
        let link = try await LinkOpener.live(protocolClasses: { [StubProtocol.self] }).open(LinkRequest(
            config: config, secret: "shh", environment: [:], tokens: tokens, isInteractive: false, signsInFirst: false,
            openURL: { _ in }, onWaiting: { _ in }, confirmedCertificate: { _ in "" }
        ))
        let read = try #require(link.read)
        #expect(String(decoding: try await read(URL(string: "https://\(host)/me")!), as: UTF8.self).contains("ana@acme.test"))
        await #expect(throws: (any Error).self) { try await read(URL(string: "https://\(host)/away")!) }
        #expect(seen.withLock { $0 } == ["Bearer tok", "Bearer tok"])
    }

    // MARK: The same one twice

    @Test func theSameAccountAgainRenewsTheOneThatIsThere() async throws {
        let accounts = Accounts()
        let first = ConnectionConfig.gmail(), second = ConnectionConfig.gmail("other", name: "Gmail 2")
        accounts.sign(first, in: "ana@acme.test")
        accounts.sign(second, in: "Ana@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.add(first, secret: "one")
        try await harness.manager.save(second, secret: "two")
        #expect(await harness.wait(first.id) { $0.status.isConnected && $0.wasThereAlready } != nil)
        // It leaves right after.
        for await states in harness.manager.states() where states.count == 1 { break }

        let kept = await harness.repository.saved
        #expect(kept.map(\.id) == [first.id] && kept.map(\.toolKey) == ["gmail"] && kept.map(\.name) == ["Gmail"])
        #expect(kept.first?.auth == second.auth)
        #expect(harness.secrets.secret(for: SecretKey.secret(first.id)) == "two")
        for key in SecretKey.all(second.id) { #expect(harness.secrets.secret(for: key) == nil) }
        #expect(await harness.names() == ["gmail_search_threads", "gmail_send"])

        // Said once: the next connection is like any other.
        await harness.manager.disconnect(id: first.id)
        await harness.manager.connect(id: first.id)
        #expect(await harness.manager.currentStates().map(\.wasThereAlready) == [false])
        await harness.manager.stop()
    }

    /// The key of the other account must not wait there for the next try.
    @Test func aKeyOfTheOtherAccountDoesNotStay() async throws {
        let accounts = Accounts([.fake("get_me", readOnly: true)])
        let harness = Harness(opener: accounts.opener)
        let ana = ConnectionConfig.service("github"), other = ConnectionConfig.service("github")
        try await harness.add(ana, secret: "ana")
        accounts.who.withLock { $0 = "bia-dev" }
        try await harness.add(other, secret: "bia")
        #expect(await harness.repository.saved.map(\.account) == ["ana-dev", "bia-dev"])

        accounts.who.withLock { $0 = "ana-dev" }
        try await harness.manager.save(other, secret: "ana")
        let state = await harness.wait(other.id) { $0.status.failure != nil }
        #expect(state?.status.failure == ConnectionError.accountInUse("ana-dev").errorDescription)
        #expect(harness.secrets.secret(for: SecretKey.secret(other.id)) == nil)
        await harness.manager.stop()
    }

    /// Nobody said whose it is, and it was somebody's: an old conversation must not find its tools here.
    @Test func anAccountThatDoesNotSayItsNameGetsOtherTools() async throws {
        let accounts = Accounts(), config = ConnectionConfig.gmail()
        accounts.sign(config, in: "ana@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.add(config, secret: "one")
        #expect(await harness.names().allSatisfy { $0.hasPrefix("gmail_") })
        accounts.sign(config, in: nil)
        try await harness.manager.save(config, secret: "two")
        _ = await harness.wait(config.id) { $0.status.isConnected && $0.config.toolKey != "gmail" }
        #expect(await harness.names().allSatisfy { $0.hasPrefix("gmail-2_") })
        await harness.manager.stop()
    }

    /// It only failed to answer once: the old conversations find their tools again.
    @Test func aServiceThatAnswersTooLateKeepsTheNames() async throws {
        let accounts = Accounts(), config = ConnectionConfig.gmail()
        accounts.sign(config, in: "ana@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.add(config, secret: "one")
        accounts.silences.withLock { $0 = 1 }
        accounts.asked.withLock { $0 = [] }
        try await harness.manager.save(config, secret: "two")
        let again = await harness.wait(config.id) { [accounts] state in
            accounts.asked.withLock { $0.count } > 1 && state.status.isConnected && state.config.account != nil
        }
        #expect(again != nil)
        #expect(await harness.names().allSatisfy { $0.hasPrefix("gmail_") })
        #expect(await harness.repository.saved.first?.toolKey == "gmail")
        await harness.manager.stop()
    }

    /// Whoever adds one again is told about that one, and not about the one of before.
    @Test func onlyTheLastOneThatWasThereIsMarked() async throws {
        let accounts = Accounts(), harness = Harness(opener: accounts.opener)
        let ana = ConnectionConfig.gmail("a"), bia = ConnectionConfig.gmail("b")
        accounts.sign(ana, in: "ana@acme.test")
        accounts.sign(bia, in: "bia@acme.test")
        try await harness.add(ana, secret: "one")
        try await harness.add(bia, secret: "one")
        for (known, address) in [(ana, "ana@acme.test"), (bia, "bia@acme.test")] {
            let again = ConnectionConfig.gmail("again")
            accounts.sign(again, in: address)
            try await harness.manager.save(again, secret: "two")
            for await states in harness.manager.states() where states.count == 2 && states.contains(where: { $0.id == known.id && $0.wasThereAlready }) { break }
            #expect(await harness.manager.currentStates().filter(\.wasThereAlready).map(\.id) == [known.id])
        }
        await harness.manager.stop()
    }

    @Test func anOlderConnectionKeepsItsPlaceAndAsksForItsAccount() async throws {
        let accounts = Accounts()
        let ana = ConnectionConfig.gmail(), bia = ConnectionConfig.gmail(name: "Gmail 2")
        accounts.sign(ana, in: "ana@acme.test")
        accounts.sign(bia, in: "bia@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.add(ana, secret: "one")
        try await harness.add(bia, secret: "one")

        accounts.sign(bia, in: "ana@acme.test")
        harness.secrets.setSecret("{}", for: SecretKey.tokens(bia.id))
        try await harness.manager.save(bia, secret: "again")
        let state = await harness.wait(bia.id) { $0.status.failure != nil }
        #expect(state?.status.failure == ConnectionError.accountInUse("ana@acme.test").errorDescription)
        #expect(state?.config.account == "bia@acme.test" && state?.tools.isEmpty == true)
        #expect(harness.secrets.secret(for: SecretKey.tokens(bia.id)) == nil)
        #expect(await harness.manager.currentStates().first?.status.isConnected == true)
        await harness.manager.stop()
    }

    /// One token of GitHub only reaches the repositories of one owner, so a person can need two.
    @Test func twoTokensOfOnePersonAreTwoConnections() async throws {
        let accounts = Accounts([.fake("get_me", readOnly: true)])
        let harness = Harness(opener: accounts.opener)
        try await harness.add(.service("github"), secret: "personal")
        try await harness.add(.service("github"), secret: "company")
        #expect(await harness.repository.saved.map(\.account) == ["ana-dev", "ana-dev"])

        let again = ConnectionConfig.service("github")
        try await harness.manager.save(again, secret: "company")
        #expect(await harness.wait(await harness.repository.saved[1].id) { $0.wasThereAlready } != nil)
        for await states in harness.manager.states() where states.count == 2 { break }
        await harness.manager.stop()
    }

    // MARK: Names of tools

    @Test func removingTheFirstAccountChangesNothingForTheSecond() async throws {
        let accounts = Accounts()
        let ana = ConnectionConfig.gmail(), bia = ConnectionConfig.gmail(name: "Gmail 2"), eva = ConnectionConfig.gmail(name: "Gmail 3")
        for (config, address) in [(ana, "ana@acme.test"), (bia, "bia@acme.test"), (eva, "eva@acme.test")] { accounts.sign(config, in: address) }
        let harness = Harness(opener: accounts.opener)
        try await harness.add(ana, secret: "one")
        try await harness.add(bia, secret: "one")
        #expect(await harness.names() == ["gmail-2_search_threads", "gmail-2_send", "gmail_search_threads", "gmail_send"])

        // Off, the first one does not lend its names either.
        var off = ana
        off.isEnabled = false
        try await harness.manager.save(off, secret: nil)
        #expect(await harness.names() == ["gmail-2_search_threads", "gmail-2_send"])
        try await harness.manager.remove(id: ana.id)

        let next = try await harness.relaunched(accounts.opener)
        #expect(await next.names() == ["gmail-2_search_threads", "gmail-2_send"])
        // What an old conversation knows by the name of the one that is gone reaches nobody, also with a new account.
        try await next.add(eva, secret: "one")
        #expect(await next.names() == ["gmail-2_search_threads", "gmail-2_send", "gmail-3_search_threads", "gmail-3_send"])
        #expect(try await next.manager.call(ToolCall(id: "1", name: "gmail_send", arguments: [:])).isError)
        #expect(try await next.manager.call(ToolCall(id: "2", name: "gmail-2_send", arguments: [:])).text == "ran send")
        await next.manager.stop()
    }

    @Test func connectionsFromBeforeKeepTheirNamesWhenTheFirstOneGoes() async throws {
        let accounts = Accounts()
        let ana = ConnectionConfig.gmail(), bia = ConnectionConfig.gmail(name: "Gmail 2")
        let harness = Harness([ana, bia], opener: accounts.opener)
        try await harness.manager.start()
        for config in [ana, bia] { await harness.wait(config.id) { $0.status.isConnected } }
        let hashed = "gmail_send_" + ToolRules.hash("\(bia.id.uuidString)/send")
        #expect(await harness.names().contains(hashed))
        try await harness.manager.remove(id: ana.id)
        let next = try await harness.relaunched(accounts.opener)
        let names = await next.names()
        #expect(names.contains(hashed) && names.count == 2)
        await next.manager.stop()
    }

    /// The names an old conversation knows were of somebody else.
    @Test func anotherPersonInTheSameConnectionGetsOtherNames() async throws {
        let accounts = Accounts(), config = ConnectionConfig.gmail()
        accounts.sign(config, in: "ana@acme.test")
        let harness = Harness(opener: accounts.opener)
        try await harness.add(config, secret: "one")
        accounts.sign(config, in: "bia@acme.test")
        try await harness.manager.save(config, secret: "two")
        #expect(await harness.wait { $0.status.isConnected && $0.config.account == "bia@acme.test" } != nil)
        #expect(await harness.names() == ["gmail-2_search_threads", "gmail-2_send"])
        await harness.manager.stop()
    }

    // MARK: One client for all

    @Test func anotherAccountUsesTheClientThatIsThere() async throws {
        let accounts = Accounts()
        let gmail = ConnectionConfig.gmail(), second = ConnectionConfig.gmail(name: "Gmail 2")
        accounts.sign(gmail, in: "ana@acme.test")
        accounts.sign(second, in: "bia@acme.test")
        var calendar = ConnectionConfig.service("google-calendar")
        calendar.auth = .oauthClient(clientID: "mine", scopes: ["events"])
        let harness = Harness(opener: accounts.opener)
        try await harness.add(gmail, secret: "shh")
        for config in [second, calendar] {
            try await harness.manager.save(config, clientOf: gmail.id)
            #expect(harness.secrets.secret(for: SecretKey.secret(config.id)) == "shh")
        }

        // Not to another company, nor to somebody who says to be Google.
        var slack = ConnectionConfig.service("slack"), fake = ConnectionConfig.gmail(name: "Gmail 3")
        slack.auth = .oauthClient(clientID: "mine", scopes: [])
        fake.transport = .http(url: URL(string: "https://mail.acme.test/mcp")!)
        for config in [slack, fake, .gmail("other")] {
            await #expect(throws: ConnectionError.self) { try await harness.manager.save(config, clientOf: gmail.id) }
            #expect(harness.secrets.secret(for: SecretKey.secret(config.id)) == nil)
        }
        await harness.manager.stop()
    }

    // MARK: Saying whose

    @Test func whatIsAskedAndShownSaysTheAccountWhenThereIsMoreThanOne() async throws {
        let accounts = Accounts([.fake("send")])
        let ana = ConnectionConfig.gmail(), bia = ConnectionConfig.gmail(name: "Gmail 2")
        accounts.sign(ana, in: "ana@acme.test")
        accounts.sign(bia, in: "bia@acme.test")
        let harness = Harness(opener: accounts.opener)
        func account() async throws -> String? {
            let tool = try #require(await harness.manager.tools().first)
            let result = ToolResult(callID: "1", content: [], structured: ["threads": [["id": "1", "subject": "Olá", "sender": "Eva"]]])
            return harness.manager.widget(for: ToolCall(id: "1", name: tool.name, arguments: [:]), tool: tool, result: result)?.account
        }
        try await harness.add(ana, secret: "one")
        #expect(try await account() == nil)
        _ = try await harness.manager.callFromApp(tool: "send", arguments: [:], connectionID: ana.id)
        try await harness.add(bia, secret: "one")
        #expect(try await account() == "ana@acme.test")
        _ = try await harness.manager.callFromApp(tool: "send", arguments: [:], connectionID: bia.id)
        let asked = harness.approvals.asked.withLock { $0 }
        #expect(asked.map(\.destination) == ["Gmail", "Gmail"] && asked.map(\.account) == [nil, "bia@acme.test"])
        await harness.manager.stop()
    }

    /// With one tool for everything, each question to PostHog would wait for a yes.
    @Test func postHogTellsReadingFromWriting() {
        #expect(ConnectionCatalog.headers(for: .service("posthog")) == ["x-posthog-mcp-mode": "cli", "x-posthog-split-writes": "true"])
    }

    @Test func onlyGitHubHearsAboutToolsets() {
        #expect(ConnectionCatalog.headers(for: .service("github")) == ["X-MCP-Toolsets": "default,actions"])
        var other = ConnectionConfig.service("github")
        other.transport = .http(url: URL(string: "https://git.acme.test/mcp")!)
        #expect(ConnectionCatalog.headers(for: other).isEmpty && ConnectionCatalog.headers(for: .service("notion")).isEmpty)
    }
}
