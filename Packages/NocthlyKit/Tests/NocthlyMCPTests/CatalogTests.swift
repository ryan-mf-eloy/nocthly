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
            "slack": "https://mcp.slack.com/mcp", "gmail": "https://gmailmcp.googleapis.com/mcp/v1",
            "google-calendar": "https://calendarmcp.googleapis.com/mcp/v1",
            "google-drive": "https://drivemcp.googleapis.com/mcp/v1", "github": "https://api.githubcopilot.com/mcp/",
            "obsidian": "https://127.0.0.1:27124/mcp/",
        ])
        #expect(Set(ConnectionCatalog.entries.map(\.id)).count == ConnectionCatalog.entries.count)
        for entry in ConnectionCatalog.entries {
            #expect(entry.helpURL.scheme == "https")
            #expect(!entry.symbol.isEmpty)
            #expect(entry.inputs.isEmpty == (entry.signIn == .oneClick))
            #expect(entry.steps.isEmpty == (entry.signIn == .oneClick))
            #expect(entry.summary.portuguese != entry.summary.english)
            #expect(ConnectionCatalog.isTrusted(.service(entry.id)))
        }
    }

    @Test func buildsConnections() throws {
        let notion = try ConnectionCatalog.notion.newConnection()
        #expect(notion.config.auth == .oauth && notion.secret == nil && notion.config.catalogID == "notion")

        let github = try ConnectionCatalog.github.newConnection([.token: " abc \n"])
        #expect(github.secret == "abc" && github.config.auth == .header(name: "Authorization", prefix: "Bearer "))

        let gmail = try ConnectionCatalog.gmail.newConnection([.clientID: "id", .clientSecret: "s"])
        #expect(gmail.config.auth == .oauthClient(clientID: "id", scopes: ["https://www.googleapis.com/auth/gmail.modify"]))
        #expect(gmail.secret == "s")

        #expect(throws: CatalogEntry.MissingInput.self) { try ConnectionCatalog.github.newConnection() }
        #expect(throws: CatalogEntry.MissingInput.self) { try ConnectionCatalog.slack.newConnection([.clientID: "id"]) }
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
              "two": {"url": "https://a.test", "headers": {"X-Api-Key": "<your key>", "X-Other": "1"}}
            }}
            """#)
        #expect(partial.connections.map(\.config.name) == ["ok", "two"])
        #expect(partial.problems.count == 6)
        #expect(partial.connections[0].config.transport == .stdio(command: "x", arguments: [], environment: [:]))
        #expect(partial.connections[1].config.auth == .header(name: "X-Api-Key", prefix: ""))
        #expect(partial.connections[1].secret == nil)
        let inAddress = try ConnectionImport.parse(#"{"url": "https://a.test/mcp?api_key=1"}"#)
        #expect(inAddress.connections.count == 1 && inAddress.problems.count == 1)
        for problem in partial.problems { #expect(problem.contains(": ")) }
        // Unlike a variable, an argument is not kept in the keychain.
        let inArguments = try ConnectionImport.parse(#"{"command": "npx", "args": ["x", "--api-key", "abc"], "env": {"TOKEN": "a"}}"#)
        #expect(inArguments.connections.count == 1 && inArguments.problems.count == 1)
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
