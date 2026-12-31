import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite struct LoopbackListenerTests {
    private func get(_ url: URL) async throws -> Int {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return (try await session.data(from: url).1 as? HTTPURLResponse)?.statusCode ?? 0
    }

    @Test func acceptsOnlyItsOwnRedirect() async throws {
        let listener = try LoopbackListener()
        let base = listener.redirectURI.absoluteString
        #expect(base == "http://127.0.0.1:\(listener.port)/callback")
        #expect(try await get(URL(string: base + "?code=1&state=right")!) == 400)
        listener.expect(state: "right")
        #expect(try await get(URL(string: base + "?code=1&state=wrong")!) == 400)
        #expect(try await get(URL(string: base + "?code=1")!) == 400)
        #expect(try await get(URL(string: "http://127.0.0.1:\(listener.port)/other?code=1&state=right")!) == 404)
        #expect(try await get(URL(string: base + "?code=1&state=right")!) == 200)
        guard case .redirect(let url) = try await listener.waitForRedirect() else { return #expect(Bool(false)) }
        #expect(url.query == "code=1&state=right")
        listener.close()
    }

    @Test func reportsRefusals() throws {
        func outcome(_ query: String) -> LoopbackListener.Outcome? {
            LoopbackListener.outcome(of: URL(string: "http://127.0.0.1:1/callback?\(query)")!, state: "s")
        }
        guard case .refused(nil)? = outcome("error=access_denied&state=s") else { return #expect(Bool(false)) }
        guard case .refused("Bad thing")? = outcome("error=server_error&error_description=Bad+thing&state=s") else {
            return #expect(Bool(false))
        }
        #expect(outcome("error=access_denied&state=other") == nil)
        func reason(_ sender: String) -> String? {
            let url = URL(string: "http://127.0.0.1:1/callback?error=server_error&error_description=Call+this+number&state=s&iss=\(sender)")!
            guard case .refused(let reason)? = LoopbackListener.outcome(of: url, state: "s", issuer: "https://auth.test") else { return nil }
            return reason
        }
        #expect(reason("https://auth.test/") == "Call this number")
        // What another server says is not shown.
        #expect(reason("https://evil.test")?.contains("number") == false)
        #expect(LoopbackListener.requestedURL("POST /callback HTTP/1.1", port: 1) == nil)
        #expect(LoopbackListener.requestedURL("GET //evil.test/callback HTTP/1.1", port: 1) == nil)
        #expect(LoopbackListener.requestedURL("GET http://evil.test/callback HTTP/1.1", port: 1) == nil)
    }

    @Test func cancellationEndsTheWait() async throws {
        let listener = try LoopbackListener()
        let task = Task { try await listener.waitForRedirect() }
        await Task.yield()
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        await #expect(throws: CancellationError.self) { _ = try await listener.waitForRedirect() }
    }

    @Test func googleGetsItsParameters() {
        let url = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?scope=a%2Bb&prompt=select_account")!
        #expect(BrowserSignIn.adjusted(url).query == "scope=a%2Bb&prompt=select_account&access_type=offline")
        let bare = URL(string: "https://accounts.google.com/o/oauth2/v2/auth?a=1")!
        // Without knowing whose, it asks. For one that is known, it goes straight there.
        #expect(BrowserSignIn.adjusted(bare).query == "a=1&access_type=offline&prompt=select_account%20consent")
        #expect(BrowserSignIn.adjusted(bare, account: "ana+x@acme.test").query == "a=1&access_type=offline&prompt=consent&login_hint=ana%2Bx%40acme%2Etest")
        let other = URL(string: "https://auth.test/authorize?a=1")!
        #expect(BrowserSignIn.adjusted(other) == other)
        let gitHub = URL(string: "https://github.com/login/oauth/authorize?a=1")!
        #expect(BrowserSignIn.adjusted(gitHub).query == "a=1&prompt=select_account")
        #expect(BrowserSignIn.adjusted(gitHub, account: "ana-dev").query == "a=1&login=ana%2Ddev")
    }
}

/// An MCP server behind OAuth, both made of canned answers.
final class SecuredService: Sendable {
    struct Log {
        var registrations: [JSONValue] = []
        var tokenRequests: [[String: String]] = []
        var valid: Set<String> = []
        var refresh: String?
        var issued = 0
        var pages: [URL] = []
        var isListOpen = false
        var expiresIn = 3600
        /// The session the server knows. Requests with another one get a 404.
        var session: String?
        var starts = 0
        /// Of every request to the server, by lowercase name.
        var headers: [[String: String]] = []
        /// What a call needs besides a valid token, and what each token was issued for.
        var callScope: String?
        var scopes: [String: Set<String>] = [:]
    }

    let host = "mcp-\(UUID().uuidString.lowercased()).test"
    let log = MutexBox(Log())
    private let supportsRegistration: Bool
    var url: URL { URL(string: "https://\(host)/mcp")! }
    private var issuer: String { "https://auth.\(host)" }

    init(supportsRegistration: Bool = true) {
        self.supportsRegistration = supportsRegistration
        StubProtocol.services.withLock {
            $0[host] = { [weak self] in self?.answer($0) ?? .status(500) }
            $0["auth.\(host)"] = { [weak self] in self?.authorize($0) ?? .status(500) }
        }
    }

    deinit { StubProtocol.services.withLock { [host] in $0[host] = nil; $0["auth.\(host)"] = nil } }

    var opener: LinkOpener { .live(protocolClasses: { [StubProtocol.self] }) }

    /// What a browser does with the sign-in page: the person agrees, and the service sends it back.
    func browse(_ page: URL, answer: String = "code=the-code") async {
        log.withLock { $0.pages.append(page) }
        let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let values = items.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        guard let back = values["redirect_uri"], let state = values["state"],
            let url = URL(string: "\(back)?\(answer)&state=\(state)")
        else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        _ = try? await session.data(from: url)
    }

    private func answer(_ request: StubRequest) -> StubResponse {
        if request.url.path.hasPrefix("/.well-known/oauth-protected-resource") {
            return .json([
                "resource": .string(url.absoluteString), "authorization_servers": [.string(issuer)],
                "scopes_supported": ["everything", "read"],
            ])
        }
        guard request.url.path == "/mcp" else { return .status(404) }
        log.withLock { $0.headers.append(request.headers.reduce(into: [:]) { $0[$1.key.lowercased()] = $1.value }) }
        let token = request.headers.first { $0.key.lowercased() == "authorization" }?.value.replacingOccurrences(of: "Bearer ", with: "")
        let isValid = log.withLock { token.map($0.valid.contains) ?? false }
        let message = (try? JSONValue(parsing: request.body)) ?? .null
        let isOpen = log.withLock { $0.isListOpen } && message["method"]?.stringValue != "tools/call"
        guard isValid || isOpen else {
            return .status(401, headers: [
                "WWW-Authenticate": "Bearer resource_metadata=\"https://\(host)/.well-known/oauth-protected-resource/mcp\"",
            ])
        }
        if message["method"]?.stringValue == "tools/call",
            let missing = log.withLock({ log in log.callScope.flatMap { log.scopes[token ?? ""]?.contains($0) == true ? nil : $0 } }) {
            return .status(403, headers: ["WWW-Authenticate": "Bearer error=\"insufficient_scope\", scope=\"\(missing)\""])
        }
        guard request.method == "POST" else { return .status(405) }
        let method = message["method"]?.stringValue
        let session = log.withLock { log in
            if method == "initialize" { log.starts += 1 }
            return log.session
        }
        let sent = request.headers.first { $0.key.lowercased() == "mcp-session-id" }?.value
        if let session, method != "initialize", method != "server/discover", sent != session { return .status(404) }
        guard let id = message["id"] else { return .status(202) }
        let result: JSONValue
        switch method {
        case "initialize":
            result = [
                "protocolVersion": message["params"]?["protocolVersion"] ?? "2025-06-18", "capabilities": ["tools": [:]],
                "serverInfo": ["name": "secured", "version": "1"],
            ]
        case "tools/list":
            result = ["tools": [["name": "read", "inputSchema": ["type": "object"], "annotations": ["readOnlyHint": true]]]]
        case "tools/call": result = ["content": [["type": "text", "text": "secret data"]]]
        default:
            return .json(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "no such method"]])
        }
        var response = StubResponse.json(["jsonrpc": "2.0", "id": id, "result": result])
        if let session, method == "initialize" { response.headers["Mcp-Session-Id"] = session }
        return response
    }

    private func authorize(_ request: StubRequest) -> StubResponse {
        switch request.url.path {
        case "/.well-known/oauth-authorization-server", "/.well-known/openid-configuration":
            var metadata: [String: JSONValue] = [
                "issuer": .string(issuer), "authorization_endpoint": .string(issuer + "/authorize"),
                "token_endpoint": .string(issuer + "/token"), "response_types_supported": ["code"],
                "code_challenge_methods_supported": ["S256"],
                "token_endpoint_auth_methods_supported": ["none", "client_secret_post"],
                "grant_types_supported": ["authorization_code", "refresh_token"],
            ]
            if supportsRegistration { metadata["registration_endpoint"] = .string(issuer + "/register") }
            return .json(.object(metadata))
        case "/register":
            let body = (try? JSONValue(parsing: request.body)) ?? .null
            log.withLock { $0.registrations.append(body) }
            var client = body.objectValue ?? [:]
            client["client_id"] = "registered"
            return .json(.object(client), status: 201)
        case "/token":
            let form = request.form
            return log.withLock { log in
                log.tokenRequests.append(form)
                if form["grant_type"] == "refresh_token", form["refresh_token"] != log.refresh {
                    return .json(["error": "invalid_grant"], status: 400)
                }
                log.issued += 1
                let token = "token-\(log.issued)"
                log.valid = [token]
                // The page the person agreed on says what the token is for.
                if form["grant_type"] == "authorization_code" {
                    let page = log.pages.last.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
                    log.scopes[token] = Set(page?.queryItems?.first { $0.name == "scope" }?.value?.split(separator: " ").map(String.init) ?? [])
                }
                log.refresh = "refresh-\(log.issued)"
                return .json([
                    "access_token": .string(token), "token_type": "Bearer", "expires_in": .int(log.expiresIn),
                    "refresh_token": .string(log.refresh ?? ""),
                ])
            }
        default:
            return .status(404)
        }
    }
}

@Suite struct SignInTests {
    private func config(_ service: SecuredService, _ auth: ConnectionAuth = .oauth) -> ConnectionConfig {
        ConnectionConfig(name: "Secured", transport: .http(url: service.url), auth: auth)
    }

    @Test func signsInOnceAndRemembers() async throws {
        let service = SecuredService()
        let secrets = InMemorySecretStore()
        let config = config(service)
        let first = Harness([config], opener: service.opener, secrets: secrets) { [service] in await service.browse($0) }
        await first.manager.connect(id: config.id)
        let state = await first.manager.currentStates()[0]
        #expect(state.status == .connected(toolCount: 1), "\(state.status)")

        let log = service.log.withLock { $0 }
        #expect(log.registrations.count == 1)
        #expect(log.registrations[0]["application_type"] == "native")
        let page = try #require(URLComponents(url: log.pages[0], resolvingAgainstBaseURL: false)?.queryItems)
        let query = page.reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        #expect(query["code_challenge_method"] == "S256" && query["code_challenge"]?.isEmpty == false)
        #expect(query["redirect_uri"]?.wholeMatch(of: /http:\/\/127\.0\.0\.1:\d+\/callback/) != nil)
        #expect(log.tokenRequests[0]["code_verifier"]?.isEmpty == false)
        #expect(log.tokenRequests[0]["redirect_uri"] == query["redirect_uri"])

        let result = try await first.manager.call(ToolCall(id: "1", name: "secured_read", arguments: [:]))
        #expect(result.text == "secret data" && !result.isError)
        await first.manager.stop()

        // The next launch uses the saved token.
        let second = Harness([config], opener: service.opener, secrets: secrets) { [service] in await service.browse($0) }
        try await second.manager.start()
        #expect(await second.wait { $0.status.isConnected } != nil)
        #expect(service.log.withLock { $0.pages.count } == 1)

        // A token that no longer works is renewed without the browser.
        await second.manager.stop()
        service.log.withLock { $0.valid = [] }
        let third = Harness([config], opener: service.opener, secrets: secrets) { [service] in await service.browse($0) }
        try await third.manager.start()
        #expect(await third.wait { $0.status.isConnected } != nil)
        #expect(service.log.withLock { $0.pages.count } == 1)
        #expect(service.log.withLock { $0.tokenRequests.last?["grant_type"] } == "refresh_token")

        try await third.manager.remove(id: config.id)
        for key in SecretKey.all(config.id) { #expect(secrets.secret(for: key) == nil) }
    }

    @Test func neverOpensTheBrowserUnasked() async throws {
        let service = SecuredService()
        let config = config(service)
        let harness = Harness([config], opener: service.opener) { [service] in await service.browse($0) }
        try await harness.manager.start()
        let state = await harness.wait { $0.status.failure != nil }
        #expect(state?.status.failure == ConnectionError.signInRequired.errorDescription)
        #expect(service.log.withLock { $0.pages.isEmpty && $0.registrations.isEmpty })
    }

    @Test func signsInFirstWithTheOwnClient() async throws {
        let service = SecuredService(supportsRegistration: false)
        // Google lists its tools to anyone, and only objects when one is called.
        service.log.withLock { $0.isListOpen = true }
        let config = config(service, .oauthClient(clientID: "mine", scopes: ["read"]))
        let harness = Harness(opener: service.opener) { [service] in await service.browse($0) }
        try await harness.manager.save(config, secret: "shh")
        let state = await harness.wait { $0.status.isConnected || $0.status.failure != nil }
        try #require(state?.status == .connected(toolCount: 1), "\(String(describing: state?.status))")
        let log = service.log.withLock { $0 }
        #expect(log.registrations.isEmpty && log.pages.count == 1)
        #expect(log.pages[0].query?.contains("scope=read&") == true || log.pages[0].query?.hasSuffix("scope=read") == true)
        #expect(log.tokenRequests[0]["client_id"] == "mine" && log.tokenRequests[0]["client_secret"] == "shh")
        #expect(try await harness.manager.call(ToolCall(id: "1", name: "secured_read", arguments: [:])).text == "secret data")
        await harness.manager.stop()
    }

    @Test func aServerWithoutRegistrationTakesAnAppOfThePerson() async throws {
        let service = SecuredService(supportsRegistration: false)
        var config = config(service)
        let harness = Harness([config], opener: service.opener) { [service] in await service.browse($0) }
        await harness.manager.connect(id: config.id)
        let failure = await harness.manager.currentStates()[0].status.failure
        #expect(failure?.contains(L("Edite a conexão", "Edit the connection")) == true, "\(failure ?? "")")

        config.auth = .oauthClient(clientID: "mine", scopes: [])
        try await harness.manager.save(config, secret: "shh")
        #expect(await harness.wait { $0.status.isConnected } != nil)
        await harness.manager.stop()
    }

    @Test func asksForSignInWhenACallNeedsIt() async throws {
        let service = SecuredService()
        service.log.withLock { $0.isListOpen = true }
        let config = config(service)
        let harness = Harness([config], opener: service.opener) { [service] in await service.browse($0) }
        try await harness.manager.start()
        #expect(await harness.wait { $0.status.isConnected } != nil)
        let refused = try await harness.manager.call(ToolCall(id: "1", name: "secured_read", arguments: [:]))
        #expect(refused.isError && refused.text == ConnectionError.signInRequired.errorDescription)
        #expect(service.log.withLock { $0.pages.isEmpty })
        #expect(await harness.manager.currentStates()[0].status.failure != nil)

        await harness.manager.connect(id: config.id)
        #expect(service.log.withLock { $0.pages.count } == 1)
        #expect(try await harness.manager.call(ToolCall(id: "2", name: "secured_read", arguments: [:])).text == "secret data")
        await harness.manager.stop()
    }

    /// A server may ask for more than the first sign-in did, and only when a tool needs it.
    @Test(arguments: [ConnectionAuth.oauth, .oauthClient(clientID: "mine", scopes: ["read"])])
    func asksForMoreWhenACallNeedsIt(_ auth: ConnectionAuth) async throws {
        let service = SecuredService()
        service.log.withLock { $0.callScope = "write" }
        let config = config(service, auth)
        let harness = Harness([config], opener: service.opener) { [service] in await service.browse($0) }
        await harness.manager.connect(id: config.id)
        #expect(await harness.manager.currentStates()[0].status.isConnected)
        let call = ToolCall(id: "1", name: "secured_read", arguments: [:])
        let refused = try await harness.manager.call(call)
        #expect(refused.isError && refused.text == ConnectionError.signInRequired.errorDescription)
        // The browser waits for the person.
        #expect(service.log.withLock { $0.pages.count } == 1)

        await harness.manager.connect(id: config.id)
        #expect(service.log.withLock { $0.pages.count } == 2)
        let page = try #require(service.log.withLock { $0.pages.last })
        let asked = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "scope" }?.value
        let scopes = Set((asked ?? "").split(separator: " ").map(String.init))
        #expect(scopes.isSuperset(of: ["read", "write"]))
        #expect(try await harness.manager.call(call).text == "secret data")
        await harness.manager.stop()

        // Later the token is renewed without a page, for as much as the person agreed to.
        service.log.withLock { $0.valid = [] }
        let next = Harness(await harness.repository.saved, opener: service.opener, secrets: harness.secrets) { [service] in await service.browse($0) }
        try await next.manager.start()
        #expect(await next.wait { $0.status.isConnected } != nil)
        let renewal = service.log.withLock { $0.tokenRequests.last }
        #expect(renewal?["grant_type"] == "refresh_token" && service.log.withLock { $0.pages.count } == 2)
        if case .oauthClient = auth { #expect(renewal?["scope"]?.split(separator: " ").contains("write") == true) }
        await next.manager.stop()
    }

    @Test func saysWhenThePersonRefuses() async throws {
        let service = SecuredService()
        let config = config(service)
        let harness = Harness([config], opener: service.opener) { [service] in
            await service.browse($0, answer: "error=access_denied")
        }
        await harness.manager.connect(id: config.id)
        #expect(await harness.manager.currentStates()[0].status.failure == ConnectionError.signInRefused(nil).errorDescription)
        #expect(service.log.withLock { $0.tokenRequests.isEmpty })
    }

    @Test func disconnectingEndsTheSignIn() async throws {
        let service = SecuredService()
        let config = config(service)
        // A browser nobody answers.
        let harness = Harness([config], opener: service.opener) { _ in }
        let connecting = Task { [manager = harness.manager] in await manager.connect(id: config.id) }
        #expect(await harness.wait { $0.status == .authorizing } != nil)
        await harness.manager.disconnect(id: config.id)
        await connecting.value
        #expect(await harness.manager.currentStates()[0].status == .disconnected)
    }

    @Test func aForgottenSessionStartsAgain() async throws {
        let service = SecuredService()
        service.log.withLock { $0.valid = ["key"]; $0.session = "one" }
        let config = config(service, .header(name: "Authorization", prefix: "Bearer"))
        let harness = Harness(opener: service.opener)
        try await harness.manager.save(config, secret: "key")
        #expect(await harness.wait { $0.status.isConnected || $0.status.failure != nil }?.status.isConnected == true)
        let call = ToolCall(id: "1", name: "secured_read", arguments: [:])
        #expect(try await harness.manager.call(call).text == "secret data")
        // The server restarted, and knows nobody.
        service.log.withLock { $0.session = "two" }
        #expect(try await harness.manager.call(call).text == "secret data")
        #expect(service.log.withLock { $0.starts } == 2)
        #expect(await harness.manager.currentStates()[0].status.isConnected)
        await harness.manager.stop()
    }

    @Test func sendsTheHeader() async throws {
        let service = SecuredService()
        service.log.withLock { $0.valid = ["key"] }
        let config = config(service, .header(name: "Authorization", prefix: "Bearer"))
        let harness = Harness(opener: service.opener)
        try await harness.manager.save(config, secret: "key")
        #expect(await harness.wait { $0.status.isConnected || $0.status.failure != nil }?.status.isConnected == true)

        try await harness.manager.save(config, secret: "wrong")
        let failed = await harness.wait { $0.status.failure != nil }
        #expect(failed?.status.failure?.contains("wrong") == false)

        // The other headers that came with a key go along, and stay when only the key changes.
        try await harness.manager.save(config, secret: "one\nX-Team: 7\nX-Region: eu: west")
        try await harness.manager.save(config, secret: "key")
        #expect(harness.secrets.secret(for: SecretKey.secret(config.id)) == "key\nX-Team: 7\nX-Region: eu: west")
        #expect(await harness.wait { $0.status.isConnected } != nil)
        let last = service.log.withLock { $0.headers.last }
        #expect(last?["authorization"] == "Bearer key" && last?["x-team"] == "7" && last?["x-region"] == "eu: west")

        // None of them takes the place of the key or of what the transport writes itself.
        try await harness.manager.save(config, secret: "key\nauthorization: Bearer other\nContent-Type: text/plain\nHost: a.test\nX-Team: 8")
        #expect(await harness.wait { $0.status.isConnected } != nil)
        let careful = service.log.withLock { $0.headers.last }
        #expect(careful?["authorization"] == "Bearer key" && careful?["x-team"] == "8")
        #expect(careful?["content-type"] == "application/json" && careful?["host"] != "a.test")

        var moved = config
        moved.transport = .http(url: URL(string: "https://elsewhere.test/mcp")!)
        try await harness.manager.save(moved, secret: nil)
        #expect(harness.secrets.secret(for: SecretKey.secret(config.id)) == nil)
        let lost = await harness.wait { [moved] in $0.config.transport == moved.transport && $0.status.failure != nil }
        #expect(lost?.status.failure == ConnectionError.missingSecret.errorDescription)
    }
}
