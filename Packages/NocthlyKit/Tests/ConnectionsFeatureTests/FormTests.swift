import Foundation
import NocthlyCore
import Testing

@testable import ConnectionsFeature

@Suite struct ShellWordsTests {
    @Test func takesACommandApart() throws {
        let words = try #require(ShellWords(#"API_KEY=abc LEVEL='very high' npx -y "@scope/server files" /Users/ana/Meus\ docs"#))
        #expect(words.variables == [.init(name: "API_KEY", value: "abc"), .init(name: "LEVEL", value: "very high")])
        #expect(words.command == "npx")
        #expect(words.arguments == ["-y", "@scope/server files", "/Users/ana/Meus docs"])
    }

    @Test func followsACommandOverSeveralLines() throws {
        let words = try #require(ShellWords("docker run -i --rm \\\n  -e TOKEN \\\r\n  mcp/server\n"))
        #expect(words.command == "docker" && words.arguments == ["run", "-i", "--rm", "-e", "TOKEN", "mcp/server"])
    }

    @Test func leavesShellSyntaxAsPlainText() throws {
        let words = try #require(ShellWords("server --out $HOME | rm '' a=b"))
        #expect(words.arguments == ["--out", "$HOME", "|", "rm", "", "a=b"])
        #expect(words.variables.isEmpty)
    }

    @Test(arguments: ["", "   ", "npx 'open", "npx \"open", "npx \\", "A=1", "''"])
    func refusesWhatIsNotACommand(_ line: String) {
        #expect(ShellWords(line) == nil)
    }

    @Test func keepsABackslashThatEscapesNothing() {
        #expect(ShellWords.split(#""C:\dir" "say \"hi\"""#) == [#"C:\dir"#, #"say "hi""#])
    }

    @Test func spellsOutWhatHides() {
        #expect(revealed("npx \u{202E}evil\u{200B}\n") == "npx \\u{202E}evil\\u{200B}\\u{A}")
        #expect(revealed("ação ~/Área") == "ação ~/Área")
    }
}

@Suite struct SetupFormTests {
    @Test func asksForWhatTheServiceNeeds() throws {
        let entry = SampleCatalog.entry("slack")
        var form = SetupForm(entry: entry)
        #expect(Set(form.problems.keys) == [.clientID, .clientSecret])
        #expect(form.build() == nil)

        form[.clientID] = " 123.456 "
        form[.clientSecret] = "shh"
        let connection = try #require(form.build())
        #expect(connection.config.auth == .oauthClient(clientID: "123.456", scopes: ["read"]))
        #expect(connection.config.catalogID == "slack")
        #expect(connection.secret == "shh")
    }

    @Test func refusesAPasteWithMoreThanTheKey() {
        var form = SetupForm(entry: SampleCatalog.entry("github"))
        form[.token] = "export TOKEN=github_pat_1"
        #expect(form.problems[.token] != nil)
        form[.token] = "github_pat_1\n"
        #expect(form.problems.isEmpty)
    }

    @Test func numbersASecondAccount() throws {
        let form = SetupForm(entry: SampleCatalog.entry("notion"), takenNames: ["Notion", "Notion 2"])
        #expect(try #require(form.build()).config.name == "Notion 3")
    }

    @Test func keepsTheSavedSecretWhenChangingTheRest() throws {
        let entry = SampleCatalog.entry("slack")
        let existing = ConnectionConfig(
            name: "Trabalho", catalogID: "slack", transport: entry.transport, auth: .oauthClient(clientID: "old", scopes: ["read"]),
            isEnabled: false, policies: ["post": .block]
        )
        var form = SetupForm(entry: entry, existing: existing, takenNames: ["Trabalho"])
        #expect(form[.clientID] == "old")
        form[.clientID] = "new"
        let changed = try #require(form.build())
        #expect(changed.id == existing.id)
        #expect(changed.config.name == "Trabalho")
        #expect(changed.config.auth == .oauthClient(clientID: "new", scopes: ["read"]))
        #expect(changed.config.policies == ["post": .block])
        #expect(changed.config.isEnabled)
        #expect(changed.secret == nil)
    }
}

@Suite struct CustomServerFormTests {
    private func web(_ address: String, _ edit: (inout CustomServerForm) -> Void = { _ in }) -> CustomServerForm {
        var form = CustomServerForm()
        form.address = address
        edit(&form)
        return form
    }

    private func command(_ line: String) -> CustomServerForm {
        var form = CustomServerForm()
        form.kind = .command
        form.command = line
        return form
    }

    @Test(arguments: [
        ("https://mcp.example.com/mcp", "https://mcp.example.com/mcp"),
        ("  mcp.example.com/mcp ", "https://mcp.example.com/mcp"),
        ("localhost:3000/mcp", "http://localhost:3000/mcp"),
        ("127.0.0.1:27124", "http://127.0.0.1:27124"),
    ])
    func completesAnAddress(_ typed: String, _ expected: String) {
        #expect(web(typed).url?.absoluteString == expected)
    }

    @Test(arguments: [
        "", "ftp://example.com", "file:///etc/passwd", "javascript://example.com", "https://", "https://user@example.com/mcp",
        "https://example.com/a b", "https://example.com/#part",
    ])
    func refusesAnAddress(_ typed: String) {
        let form = web(typed)
        #expect(form.problems[.address] != nil)
        #expect(form.build() == nil)
    }

    @Test func buildsEachWayOfSigningIn() throws {
        #expect(try #require(web("example.com").build()).config.auth == .oauth)
        #expect(try #require(web("example.com") { $0.signIn = .open }.build()).config.auth == .none)

        var form = web("example.com") { $0.signIn = .key }
        #expect(form.problems[.key] != nil)
        form.key = " abc "
        form.header = "X-Api-Key"
        form.prefix = ""
        let connection = try #require(form.build())
        #expect(connection.config.auth == .header(name: "X-Api-Key", prefix: ""))
        #expect(connection.secret == "abc")

        form.header = "X-Api-Key: a\r\nEvil"
        #expect(form.problems[.header] != nil)
    }

    @Test func anOwnOAuthAppIsOptional() throws {
        var form = web("https://mcp.example.com/mcp") { $0.clientSecret = "s" }
        #expect(form.problems[.client] != nil)
        form.clientID = " app "
        let made = try #require(form.build())
        #expect(made.config.auth == .oauthClient(clientID: "app", scopes: []))
        #expect(made.secret == "s")

        var again = CustomServerForm(existing: made.config)
        #expect(again.clientID == "app")
        #expect(try #require(again.build()).secret == nil)
        again.clientID = ""
        let plain = try #require(again.build())
        #expect(plain.config.auth == .oauth)
        #expect(plain.secret == "")
    }

    @Test func aKeyIsNotTheSecretOfAnOAuthApp() throws {
        let made = try #require(web("https://mcp.example.com/mcp") { ($0.signIn, $0.key) = (.key, "abc") }.build())
        var form = CustomServerForm(existing: made.config)
        #expect(try #require(form.build()).secret == nil)
        (form.signIn, form.clientID) = (.browser, "app")
        #expect(try #require(form.build()).secret == "")
    }

    @Test func aKeyGoesNowhereElse() {
        let existing = ConnectionConfig(
            name: "Meu", transport: .http(url: URL(filePath: "/")), auth: .header(name: "Authorization", prefix: "Bearer ")
        )
        var config = existing
        config.transport = web("https://mcp.example.com/mcp").build()?.config.transport ?? existing.transport
        var form = CustomServerForm(existing: config)
        #expect(form.problems.isEmpty)
        form.address = "https://mcp.example.com/other"
        #expect(form.problems.isEmpty)
        form.address = "https://evil.example/mcp"
        #expect(form.problems[.key] != nil)
        form.address = "http://mcp.example.com/mcp"
        #expect(form.problems[.key] != nil)
    }

    @Test func buildsACommandWithItsVariables() throws {
        var form = command("LEVEL=info TOKEN=a npx -y server")
        form.variables = [.init(name: "TOKEN", value: "b"), .init()]
        let connection = try #require(form.build())
        #expect(connection.config.transport == .stdio(command: "npx", arguments: ["-y", "server"], environment: ["LEVEL": "info", "TOKEN": "b"]))
        #expect(connection.config.auth == .none)
        #expect(connection.secret == nil)
    }

    @Test func pointsAtTheVariableThatIsWrong() {
        var form = command("npx server")
        let bad = CustomServerForm.Variable(name: "MY KEY", value: "1")
        let first = CustomServerForm.Variable(name: "A", value: "1")
        let again = CustomServerForm.Variable(name: "A", value: "2")
        form.variables = [bad, first, again]
        #expect(Set(form.problems.keys) == [.variable(bad.id), .variable(again.id)])
    }

    @Test func anExistingCommandComesBackTheSame() throws {
        let config = ConnectionConfig(name: "Arquivos", transport: .stdio(
            command: "npx", arguments: ["-y", "server", "/Users/ana/Meus docs", "it's"], environment: ["KEY": "••••••"]
        ))
        var form = CustomServerForm(existing: config)
        #expect(form.kind == .command)
        #expect(try #require(form.build()).config.transport == config.transport)
        form.variables[0].value = "new"
        #expect(try #require(form.build()).config.transport != config.transport)
    }

    @Test(arguments: [
        ("https://mcp.example.com/mcp", "Example"), ("https://api.my-tool.co.uk", "My-tool"), ("https://sentry.dev", "Sentry"),
        ("http://127.0.0.1:3000", "127.0.0.1"),
    ])
    func namesAServerAfterItsAddress(_ address: String, _ name: String) {
        #expect(web(address).finalName == name)
    }

    @Test(arguments: [
        ("npx -y @modelcontextprotocol/server-filesystem ~/Documents", "Filesystem"), ("uvx mcp-server-git@1.2", "Git"),
        ("/usr/local/bin/weather --port 1", "Weather"), ("python3 my_notes.py", "My notes"), ("uv run notes", "Notes"),
    ])
    func namesAServerAfterItsCommand(_ line: String, _ name: String) {
        #expect(command(line).finalName == name)
    }

    @Test func theTypedNameWins() {
        #expect(web("https://sentry.dev") { $0.name = " Erros " }.finalName == "Erros")
    }
}

@Suite struct ImportReviewTests {
    @Test func leavesOutWhatIsAlreadyConnected() {
        let review = ImportReview(SampleStates.found, existing: [SampleStates.files.config])
        #expect(review.items.map(\.isKnown) == [true, false, false])
        #expect(review.chosen.map(\.config.name) == ["Postgres", "Sentry"])
        #expect(review.problems.count == 1)
    }

    @Test func aChoiceCanBeChanged() {
        var review = ImportReview(SampleStates.found, existing: [])
        #expect(review.chosen.count == 3)
        review.toggle(review.items[1].id)
        review.toggle(UUID())
        #expect(review.chosen.map(\.config.name) == ["Filesystem", "Sentry"])
    }
}
