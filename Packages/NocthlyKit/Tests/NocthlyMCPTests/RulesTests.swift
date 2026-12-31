import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct ToolRulesTests {
    let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Test func namesAreValidAndStable() {
        let pattern = /[a-zA-Z0-9_-]{1,64}/
        for tool in ["search", "notion-search", "a.b/c d", "é😀", "", String(repeating: "long", count: 40)] {
            let name = ToolRules.name(key: "notion", tool: tool, connectionID: id) { _ in false }
            #expect(name.wholeMatch(of: pattern) != nil, "\(name)")
            #expect(name.hasPrefix("notion_"))
            #expect(name == ToolRules.name(key: "notion", tool: tool, connectionID: id) { _ in false })
        }
        #expect(ToolRules.name(key: "notion", tool: "notion-search", connectionID: id) { _ in false } == "notion_notion-search")
    }

    @Test func collisionsGetAHash() {
        let plain = "acme_a_b"
        let name = ToolRules.name(key: "acme", tool: "a.b", connectionID: id) { $0 == plain }
        #expect(name.hasPrefix(plain + "_") && name.count == plain.count + 9)
        let again = ToolRules.name(key: "acme", tool: "a.b", connectionID: id) { $0 == plain || $0 == name }
        #expect(again != name && again.hasPrefix(plain + "_"))
        #expect(ToolRules.name(key: "acme*", tool: "x", connectionID: id) { _ in false }.count == 15)
        #expect(ToolRules.hash("a") == "e40c292c")
    }

    @Test func servicesAreSlugs() {
        #expect(ToolRules.service(of: .service("google-calendar")) == "google-calendar")
        #expect(ToolRules.service(of: .custom("Pão & Cia_2")) == "pao-cia-2")
        #expect(ToolRules.service(of: .custom("日本")) == "mcp")
    }

    @Test func aKeyIsNeverGivenTwice() {
        var used: Set<String> = []
        func next(_ config: ConnectionConfig) -> String {
            let key = ToolRules.newKey(for: config, isTaken: used.contains)
            used.insert(key)
            return key
        }
        #expect([next(.service("gmail")), next(.service("gmail")), next(.custom("Gmail 2")), next(.service("gmail"))]
            == ["gmail", "gmail-2", "gmail-2-2", "gmail-3"])
    }

    /// What decided the names before there were keys was the order.
    @Test func connectionsFromBeforeKeepTheirNames() {
        let configs = [ConnectionConfig.service("gmail"), .service("notion"), .service("gmail"), .service("gmail")]
        let keys = ToolRules.keys(ofSaved: configs)
        #expect(configs.map { keys[$0.id] } == ["gmail", "notion", "gmail*", "gmail*"])
        let hash = ToolRules.hash("\(configs[2].id.uuidString)/search_threads")
        #expect(ToolRules.name(key: "gmail*", tool: "search_threads", connectionID: configs[2].id) { _ in false } == "gmail_search_threads_\(hash)")

        var given = configs
        given[0].toolKey = "gmail"
        #expect(ToolRules.keys(ofSaved: given).count == 3 && ToolRules.keys(ofSaved: given)[configs[2].id] == "gmail*")
    }

    @Test func annotations() {
        #expect(ToolRules.annotated([.readOnly]) == .read)
        #expect(ToolRules.annotated([]) == .write)
        #expect(ToolRules.annotated(.init(readOnlyHint: false, destructiveHint: false)) == .write)
        #expect(ToolRules.annotated(.init(readOnlyHint: true, destructiveHint: true)) == .destructive)
    }

    @Test(arguments: [
        // annotated, policy, catalog server, custom server
        (ToolAccess.read, ToolPolicy?.none, ToolAccess?.some(.read), ToolAccess?.some(.write)),
        (.write, nil, .write, .write), (.destructive, nil, .destructive, .destructive),
        (.read, .ask, .write, .write), (.write, .ask, .write, .write), (.destructive, .ask, .destructive, .destructive),
        (.read, .allow, .read, .read), (.write, .allow, .write, .write), (.destructive, .allow, .destructive, .destructive),
        (.read, .block, nil, nil), (.write, .block, nil, nil), (.destructive, .block, nil, nil),
    ])
    func policies(_ annotated: ToolAccess, _ policy: ToolPolicy?, _ trusted: ToolAccess?, _ untrusted: ToolAccess?) {
        #expect(ToolRules.access(annotated: annotated, policy: policy, isTrusted: true) == trusted)
        #expect(ToolRules.access(annotated: annotated, policy: policy, isTrusted: false) == untrusted)
    }
}

@Suite struct ConnectionRulesTests {
    private func validate(_ address: String, _ auth: ConnectionAuth = .none) throws {
        try ConnectionRules.validate(ConnectionConfig(name: "a", transport: .http(url: URL(string: address)!), auth: auth))
    }

    @Test func secretsNeedASafeAddress() throws {
        let key = ConnectionAuth.header(name: "X-Key", prefix: "")
        try validate("https://a.test/mcp", key)
        try validate("http://127.0.0.1:27123/mcp", key)
        try validate("http://home.local:8123/mcp", key)
        try validate("http://192.168.0.9/mcp", key)
        try validate("http://a.test/mcp")
        #expect(throws: ConnectionError.insecureAddress) { try validate("http://a.test/mcp", key) }
        #expect(throws: ConnectionError.insecureAddress) { try validate("http://192.168.0.9.evil.test/mcp", key) }
        #expect(throws: ConnectionError.insecureAddress) { try validate("http://192.168.0.9/mcp", .oauth) }
        #expect(throws: ConnectionError.missingClientID) { try validate("https://a.test", .oauthClient(clientID: " ", scopes: [])) }
        #expect(throws: ConnectionError.invalidAddress) { try validate("ftp://a.test") }
        #expect(throws: ConnectionError.invalidAddress) { try validate("https://user:pw@a.test") }
        #expect(throws: ConnectionError.missingSecret) { try validate("https://a.test", .header(name: "a b\n", prefix: "")) }
    }

    /// A key in a header of its own would go with a redirect to anyone.
    @Test(arguments: [
        ("https://a.test/mcp/", true), ("https://A.test:443/v2/mcp", true), ("https://b.test/mcp", false),
        ("http://a.test/mcp", false), ("https://a.test:8443/mcp", false), ("https://a.test.evil.test/mcp", false),
    ])
    func keysStayWithTheirServer(_ target: String, _ stays: Bool) throws {
        let origin = try #require(URL(string: "https://a.test/mcp")), target = try #require(URL(string: target))
        #expect(ConnectionRules.isSameOrigin(origin, target) == stays)
        #expect(ConnectionRules.followsRedirects("X-Api-Key") && !ConnectionRules.followsRedirects("authorization"))
    }

    @Test func headerValues() {
        #expect(LinkOpener.headerValue(prefix: "Bearer ", secret: "x") == "Bearer x")
        #expect(LinkOpener.headerValue(prefix: "Bearer", secret: "x") == "Bearer x")
        #expect(LinkOpener.headerValue(prefix: "", secret: "x") == "x")
        #expect(LinkOpener.headerValue(prefix: "key=", secret: "x") == "key=x")
    }

    @Test func localCertificates() {
        #expect(LocalCertificate.isEligible(URL(string: "https://127.0.0.1:27124/mcp/")!))
        for other in ["http://127.0.0.1", "https://localhost", "https://127.0.0.1.evil.test", "https://127.0.0.2", "https://[::1]"] {
            #expect(!LocalCertificate.isEligible(URL(string: other)!))
        }
        let print = String(repeating: "ab", count: 32)
        #expect(LocalCertificate.formatted(print).hasPrefix("AB:AB:") && LocalCertificate.formatted(print).count == 95)
        #expect(LocalCertificate.matches(print, LocalCertificate.formatted(print)))
        #expect(!LocalCertificate.matches("", ""))
        #expect(!LocalCertificate.matches("ab", "ab"))
    }

    @Test func failuresAreSortedOut() {
        #expect(ConnectionFailure(MCPError.transportError(URLError(.cannotConnectToHost))).canRetry)
        #expect(ConnectionFailure(HTTPStatusError(statusCode: 503)).canRetry)
        #expect(ConnectionFailure(MCPError.connectionClosed).isBrokenLink)
        for error in [HTTPStatusError(statusCode: 401), HTTPStatusError(statusCode: 403), HTTPStatusError(statusCode: 404)] {
            #expect(!ConnectionFailure(error).canRetry)
        }
        #expect(ConnectionFailure(MCPError.transportError(HTTPStatusError(statusCode: 401))).needsSignIn)
        #expect(!ConnectionFailure(ConnectionError.commandNotFound("x")).canRetry)
        #expect(ConnectionFailure(ConnectionError.processFailed("x")).canRetry)
        #expect(!ConnectionFailure(MCPError.serverError(code: -32000, message: "no")).isBrokenLink)
    }

    /// What is said decides what the person is offered to do.
    @Test func aRefusedSignInIsToldFromOneThatCannotBeMade() {
        func said(_ error: any Error, _ auth: ConnectionAuth) -> String { ConnectionFailure(error).message(auth: auth) }
        let refused = HTTPStatusError(statusCode: 401)
        #expect(said(refused, .oauth) == ConnectionError.signInRequired.errorDescription)
        #expect(Set([said(refused, .none), said(refused, .oauth), said(refused, .header(name: "Authorization", prefix: "Bearer "))]).count == 3)

        let down = said(OAuthAuthorizationError(code: .metadataUnavailable), .oauth)
        for code in [OAuthAuthorizationError.Code.registrationRequestFailed, .tokenRequestFailed] {
            for status in [429, 500, 503] { #expect(said(OAuthAuthorizationError(code: code, statusCode: status), .oauth) == down) }
            #expect(said(OAuthAuthorizationError(code: code, statusCode: 400), .oauth) != down)
        }
        #expect(said(OAuthAuthorizationError(code: .registrationRequestFailed), .oauth) == down)
    }
}
