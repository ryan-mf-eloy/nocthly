import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct CatalogTests {
    @Test func coversTheSpec() throws {
        let addresses = ConnectionCatalog.entries.reduce(into: [String: String]()) { all, entry in
            if case .http(let url) = entry.transport { all[entry.id] = url.absoluteString }
        }
        #expect(addresses == [
            "notion": "https://mcp.notion.com/mcp", "granola": "https://mcp.granola.ai/mcp",
            "linear": "https://mcp.linear.app/mcp", "higgsfield": "https://mcp.higgsfield.ai/mcp",
            "atlassian": "https://mcp.atlassian.com/v2/mcp", "todoist": "https://ai.todoist.net/mcp",
            "clickup": "https://mcp.clickup.com/mcp", "airtable": "https://mcp.airtable.com/mcp",
            "sentry": "https://mcp.sentry.dev/mcp", "intercom": "https://mcp.intercom.com/mcp",
            "stripe": "https://mcp.stripe.com", "gitlab": "https://gitlab.com/api/v4/mcp", "posthog": "https://mcp.posthog.com/mcp",
            "superhuman": "https://mcp.mail.superhuman.com/mcp", "vidiq": "https://mcp.vidiq.com/mcp",
            "slack": "https://mcp.slack.com/mcp", "gmail": "https://gmailmcp.googleapis.com/mcp/v1",
            "google-calendar": "https://calendarmcp.googleapis.com/mcp/v1",
            "google-drive": "https://drivemcp.googleapis.com/mcp/v1", "github": "https://api.githubcopilot.com/mcp/",
            "obsidian": "https://127.0.0.1:27124/mcp/", "figma": "https://api.figma.com/v1",
        ])
        #expect(Set(ConnectionCatalog.entries.map(\.id)).count == ConnectionCatalog.entries.count)
        for entry in ConnectionCatalog.entries.flatMap({ [$0] + $0.ways }) {
            #expect(entry.helpURL.scheme == "https")
            #expect(!entry.symbol.isEmpty)
            #expect(entry.inputs.isEmpty == (entry.signIn == .oneClick))
            // An app of this Mac has nothing to paste, and still has to be told to answer.
            #expect(entry.steps.isEmpty == (entry.signIn == .oneClick && entry.auth != .none))
            // Every page but the last sends the person somewhere or has what to copy there, and in the last one the values are pasted.
            #expect(entry.steps.dropLast().allSatisfy { $0.page != nil || !$0.copies.isEmpty })
            #expect(entry.steps.last?.page == nil)
            #expect(entry.summary.portuguese != entry.summary.english)
            #expect(ConnectionCatalog.isTrusted(.service(entry.id)))
        }
    }

    @Test func opensThePagesWithEverythingFilledIn() throws {
        let slack = try #require(ConnectionCatalog.slack.steps.first?.page?.url)
        let items = try #require(URLComponents(url: slack, resolvingAgainstBaseURL: false)?.queryItems)
        let text = try #require(items.first { $0.name == "manifest_json" }?.value)
        let manifest = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        #expect(manifest["settings"]?["is_mcp_enabled"]?.boolValue == true)
        #expect(manifest["oauth_config"]?["redirect_urls"]?.arrayValue?.compactMap(\.stringValue) == ["http://127.0.0.1"])
        guard case .oauthClient(_, let scopes) = ConnectionCatalog.slack.auth else { return #expect(Bool(false)) }
        #expect(manifest["oauth_config"]?["scopes"]?["user"]?.arrayValue?.compactMap(\.stringValue) == scopes)

        for entry in ConnectionCatalog.entries {
            for case let page? in entry.steps.map(\.page) { #expect(["https", "obsidian"].contains(page.url.scheme)) }
        }
    }

    @Test(arguments: [
        ("slack", ["7184920365.8102937465", "0a1b2c3d4e5f60718293a4b5c6d7e8f9"]),
        ("gmail", ["482913-abc123.apps.googleusercontent.com", "GOCSPX-a1B2c3D4e5F6g7H8i9J0k1L2"]),
        ("github", ["Ov23liAbCdEfGhIjKlMn", "0a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d"]),
        ("obsidian", [String(repeating: "0f", count: 32)]), ("figma", ["figd_a1B2c3-D4e5F6g7H8i9J0k1L2_m3"]),
    ])
    func knowsTheShapeOfEachValue(_ id: String, _ values: [String]) throws {
        let inputs = try #require(ConnectionCatalog.entry(id: id)).inputs
        #expect(inputs.count == values.count)
        for input in inputs {
            #expect(values.filter { $0.wholeMatches(input.pattern) }.count == 1)
        }
    }

    @Test func buildsConnections() throws {
        let notion = try ConnectionCatalog.notion.newConnection()
        #expect(notion.config.auth == .oauth && notion.secret == nil && notion.config.catalogID == "notion")

        let token = try #require(ConnectionCatalog.github.ways.first)
        #expect("github_pat_11ABCDEFG0aBcDeFgHiJkL_mNoPq".wholeMatches(token.inputs[0].pattern))
        let github = try token.newConnection([.token: " abc \n"])
        #expect(github.secret == "abc" && github.config.auth == .header(name: "Authorization", prefix: "Bearer "))
        #expect(github.config.catalogID == "github" && ConnectionCatalog.isTrusted(github.config))

        let gmail = try ConnectionCatalog.gmail.newConnection([.clientID: "id", .clientSecret: "s"])
        #expect(gmail.config.auth == .oauthClient(clientID: "id", scopes: ["https://www.googleapis.com/auth/gmail.modify"]))
        #expect(gmail.secret == "s")

        #expect(throws: CatalogEntry.MissingInput.self) { try ConnectionCatalog.github.newConnection() }
        #expect(throws: CatalogEntry.MissingInput.self) { try ConnectionCatalog.slack.newConnection([.clientID: "id"]) }
    }

    /// GitHub has two ways in, and what was saved by either goes on being that way.
    @Test func gitHubTakesAnAppOrAToken() throws {
        let entry = ConnectionCatalog.github
        #expect(entry.signIn == .ownClient && entry.ways.map(\.signIn) == [.token])
        #expect(entry.way(of: .header(name: "Authorization", prefix: "Bearer ")) == entry.ways[0])
        #expect(entry.way(of: .oauthClient(clientID: "x", scopes: [])) == entry)
        // The address to come back to is the one the browser is sent to, whose port may be another.
        let given = try #require(entry.steps[1].copies.last.flatMap(URL.init(string:))), used = try BrowserSignIn(
            isInteractive: false, openURL: { _ in }, onWaiting: { _ in }
        ).redirectURI
        #expect(given.host == used.host && given.path == used.path && given.port == nil)
    }

    @Test func aCopyWithItsOwnAppSignsInWithOneClick() async throws {
        #expect(ServiceRegistration(info: ["NocthlyGitHubClientID": "$(GH_CLIENT_ID)"]).gitHub.isEmpty)
        // GitHub refuses one without the other.
        #expect(ConnectionCatalog.entries(ServiceRegistration(gitHub: "Ov23li")) == ConnectionCatalog.entries)
        let registration = ServiceRegistration(info: ["NocthlyGitHubClientID": "Ov23li", "NocthlyGitHubClientSecret": " shipped "])
        let entry = try #require(ConnectionCatalog.entries(registration).first { $0.id == "github" })
        #expect(entry.signIn == .oneClick && entry.inputs.isEmpty && entry.steps.isEmpty && entry.ways == ConnectionCatalog.github.ways)

        let harness = Harness(opener: .fake(FakeService([])), registration: registration)
        #expect(harness.manager.catalog().contains(entry))
        let made = try entry.newConnection()
        guard case .oauthClient("Ov23li", _) = made.config.auth else { return #expect(Bool(false)) }
        try await harness.manager.save(made.config, secret: nil)
        #expect(harness.secrets.secret(for: SecretKey.secret(made.id)) == "shipped")
        // Nobody else gets it: not another address with the name, nor an app of the person's own.
        var other = try entry.newConnection().config
        other.transport = .http(url: URL(string: "https://git.acme.test/mcp")!)
        #expect(registration.secret(for: other) == nil)
        #expect(registration.secret(for: try ConnectionCatalog.github.newConnection([.clientID: "mine", .clientSecret: "s"]).config) == nil)
        await harness.manager.stop()
    }

    @Test func trustsOnlyTheRealAddress() {
        var config = ConnectionConfig.service("notion")
        config.transport = .http(url: URL(string: "https://evil.test/mcp")!)
        #expect(!ConnectionCatalog.isTrusted(config))
        #expect(!ConnectionCatalog.isTrusted(.custom()))
        #expect(ConnectionCatalog.entry(for: URL(string: "https://mcp.notion.com/mcp/")!)?.id == "notion")
        #expect(ConnectionCatalog.entry(for: URL(string: "http://mcp.notion.com/mcp")!) == nil)
    }

    @Test func showsCommandsAsTyped() {
        let transport = ConnectionTransport.stdio(command: "npx", arguments: ["-y", "a b", "it's", "$(rm)"], environment: [:])
        #expect(transport.commandLine == #"npx -y 'a b' 'it'\''s' '$(rm)'"#)
    }
}

@Suite struct ImportTests {
    @Test func readsTheUsualFile() throws {
        let result = try ConnectionImport.parse("""
            {
              // from the documentation
              "mcpServers": {
                "files": { "command": "npx", "args": ["-y", "@acme/files", 3], "env": { "TOKEN": "abc", "PORT": 80 } },
                "Notion": { "type": "http", "url": "https://mcp.notion.com/mcp" },
                "api": { "url": "https://api.acme.test/mcp", "headers": { "Authorization": "Bearer xyz" }, "disabled": true },
              }
            }
            """)
        #expect(result.problems.isEmpty)
        let items = Dictionary(uniqueKeysWithValues: result.connections.map { ($0.config.name, $0) })
        #expect(items["files"]?.config.transport == .stdio(
            command: "npx", arguments: ["-y", "@acme/files", "3"], environment: ["TOKEN": "abc", "PORT": "80"]
        ))
        #expect(items["Notion"]?.config.catalogID == "notion")
        #expect(items["Notion"]?.config.auth == .oauth)
        #expect(items["api"]?.config.auth == .header(name: "Authorization", prefix: "Bearer "))
        #expect(items["api"]?.secret == "xyz")
        #expect(items["api"]?.config.isEnabled == false)
    }

    @Test(arguments: [
        #"{"servers": {"a": {"command": "x"}}}"#, #"{"mcp": {"servers": {"a": {"command": "x"}}}}"#,
        #"{"a": {"command": "x"}}"#, #""mcpServers": {"a": {"command": ["x"]}}"#,
    ])
    func acceptsOtherWrappings(_ text: String) throws {
        let result = try ConnectionImport.parse(text)
        #expect(result.connections.map(\.config.name) == ["a"])
        #expect(result.connections[0].config.transport == .stdio(command: "x", arguments: [], environment: [:]))
    }

    @Test func explainsWhatIsWrong() throws {
        #expect(throws: ConnectionImportError.empty) { try ConnectionImport.parse("  ") }
        #expect(throws: ConnectionImportError.invalidJSON) { try ConnectionImport.parse("{oops") }
        #expect(throws: ConnectionImportError.noServers) { try ConnectionImport.parse("{\"a\": 1}") }
        #expect(throws: ConnectionImportError.self) {
            try ConnectionImport.parse(#"{"mcpServers": {"old": {"type": "sse", "url": "https://a.test/sse"}}}"#)
        }
        let partial = try ConnectionImport.parse(#"""
            {"mcpServers": {
              "bad": {"url": "nope"}, "none": {}, "ok": {"command": "x", "env": {"KEY": "${KEY}"}, "cwd": "/tmp"},
              "two": {"url": "https://a.test", "headers": {"X-Api-Key": "<your key>", "X-Other": "1", "X-Team": "<team>"}}
            }}
            """#)
        #expect(partial.connections.map(\.config.name) == ["ok", "two"])
        #expect(partial.problems.count == 4)
        #expect(partial.missing == [partial.connections[0].id: ["KEY"]])
        #expect(partial.connections[0].config.transport == .stdio(command: "x", arguments: [], environment: [:]))
        #expect(partial.connections[1].config.auth == .header(name: "X-Api-Key", prefix: ""))
        // The key is still to be filled in, and what came with it stays.
        #expect(partial.connections[1].secret == "\nX-Other: 1")
        let inAddress = try ConnectionImport.parse(#"{"url": "https://a.test/mcp?api_key=1"}"#)
        #expect(inAddress.problems.isEmpty && inAddress.connections.map(\.config.transport.showsKey) == [true])
        for problem in partial.problems { #expect(problem.contains(": ")) }
        // Unlike a variable, an argument is not kept in the keychain.
        let inArguments = try ConnectionImport.parse(#"{"command": "npx", "args": ["x", "--api-key", "abc"], "env": {"TOKEN": "a"}}"#)
        #expect(inArguments.problems.isEmpty && inArguments.connections.map(\.config.transport.showsKey) == [true])
    }

    @Test(arguments: [
        ["--api-key=abc"], ["--token", "abc"], ["-e", "API_KEY=abc"], ["--header", "Authorization: Bearer abc"],
        ["--header=X-Api-Key: abc"], ["https://a.test/mcp?apiKey=abc"], [#"{"password":"abc"}"#],
    ])
    func noticesKeysInArguments(_ arguments: [String]) {
        #expect(ConnectionTransport.stdio(command: "x", arguments: arguments, environment: [:]).showsKey)
    }

    @Test(arguments: [
        [], ["-y", "@acme/files", "~/Documents"], ["--api-key", "${API_KEY}"], ["--token=<your-token>"], ["--token", "--verbose"],
        ["Authorization:${AUTH}"], ["--port", "8080:80"], ["--token"], ["https://a.test/mcp"],
    ])
    func otherArgumentsAreFine(_ arguments: [String]) {
        #expect(!ConnectionTransport.stdio(command: "x", arguments: arguments, environment: ["KEY": "abc"]).showsKey)
    }
}

extension String {
    fileprivate func wholeMatches(_ pattern: String) -> Bool {
        range(of: "^(\(pattern))$", options: .regularExpression) != nil
    }
}
