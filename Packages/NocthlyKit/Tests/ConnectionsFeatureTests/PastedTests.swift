import Foundation
import NocthlyCore
import Testing

@testable import ConnectionsFeature

@Suite struct PastedTests {
    private func read(_ text: String) -> Pasted {
        PasteReader(catalog: SampleCatalog.entries, json: SampleConnections().readImport).read(text)
    }

    private func service(_ text: String) -> String? { if case .service(let entry) = read(text) { entry.id } else { nil } }
    private func address(_ text: String) -> CustomServerForm? { if case .address(let form) = read(text) { form } else { nil } }
    private func servers(_ text: String) -> ConnectionImport? { if case .servers(let found) = read(text) { found } else { nil } }

    @Test(arguments: [
        ("https://mcp.linear.com/mcp", "linear"), (" mcp.notion.com ", "notion"), ("https://notion.com", "notion"), ("Notion", "notion"),
        ("agenda", "google-calendar"), ("calendar", "google-calendar"), ("drive", "google-drive"), ("e-mail", "gmail"), ("GitH", "github"),
        ("youtube", "vidiq"), ("https://gitlab.com", "gitlab"), ("PostHog", "posthog"),
        ("https://127.0.0.1:27124/mcp/", "obsidian"), ("claude mcp add --transport http linear https://mcp.linear.com/mcp", "linear"),
        (#"{"mcpServers": {"tasks": {"url": "https://mcp.linear.com/mcp"}}}"#, "linear"),
        ("npx -y mcp-remote https://mcp.linear.com/sse", "linear"),
    ])
    func knowsTheServices(_ text: String, _ id: String) {
        #expect(service(text) == id)
    }

    @Test(arguments: [
        ("https://mcp.example.com/mcp", CustomServerForm.SignIn.browser), ("mcp.example.com/mcp", .browser),
        ("localhost:3000/mcp", .browser), ("http://192.168.0.4:8080/mcp", .open),
    ])
    func knowsAnAddress(_ text: String, _ signIn: CustomServerForm.SignIn) throws {
        let form = try #require(address(text))
        #expect(form.signIn == signIn && form.build() != nil)
    }

    /// A company's own GitLab is not gitlab.com, and answers at the same path.
    @Test func aGitLabOfOnesOwnIsReachedWhereItAnswers() throws {
        for text in ["gitlab.acme.com", "https://gitlab.acme.com/"] {
            #expect(try #require(address(text)).url?.absoluteString == "https://gitlab.acme.com/api/v4/mcp")
        }
        #expect(address("https://code.acme.com/api/v4/mcp") != nil)
    }

    /// The program would be given a token, so that is what is asked for.
    @Test func aProgramForGitHubIsConnectedWithAToken() throws {
        #expect(try #require(address("npx -y mcp-remote https://api.githubcopilot.com/mcp/")).signIn == .key)
    }

    @Test func knowsACommand() throws {
        let found = try #require(servers("```bash\n$ API_KEY=<your-key> LEVEL=info npx -y \\\n  @acme/server-files \u{201C}/Users/ana/Meus docs\u{201D}\n```"))
        let connection = try #require(found.connections.first)
        #expect(connection.config.name == "Files")
        #expect(connection.config.transport == .stdio(
            command: "npx", arguments: ["-y", "@acme/server-files", "/Users/ana/Meus docs"], environment: ["LEVEL": "info"]
        ))
        #expect(found.missing == [connection.id: ["API_KEY"]])
    }

    @Test(arguments: [
        "claude mcp add files -e TOKEN=a -- npx -y @acme/files --root /tmp", "codex mcp add files --env TOKEN=a -- npx -y @acme/files --root /tmp",
        "claude mcp add-json files '{\"command\": \"npx\", \"args\": [\"-y\", \"@acme/files\", \"--root\", \"/tmp\"], \"env\": {\"TOKEN\": \"a\"}}'",
        "claude mcp add --scope user -e TOKEN=a files npx -y @acme/files --root /tmp",
        "codex mcp add files --env=TOKEN=a -- npx -y @acme/files --root /tmp",
        "claude mcp add --scope=user files --env=TOKEN=a -- npx -y @acme/files --root /tmp",
    ])
    func readsTheCommandsOfOtherApps(_ text: String) throws {
        let connection = try #require(servers(text)?.connections.first)
        #expect(connection.config.name == "files")
        #expect(connection.config.transport == .stdio(command: "npx", arguments: ["-y", "@acme/files", "--root", "/tmp"], environment: ["TOKEN": "a"]))
    }

    @Test func aProgramInAFolderWithSpacesStaysWhole() throws {
        let text = #"claude mcp add files -- "/Applications/My App.app/Contents/MacOS/server" --root "/tmp/a b""#
        #expect(try #require(servers(text)?.connections.first).config.transport == .stdio(
            command: "/Applications/My App.app/Contents/MacOS/server", arguments: ["--root", "/tmp/a b"], environment: [:]
        ))
    }

    @Test func readsAKeyInAHeader() throws {
        let form = try #require(address(#"claude mcp add --transport http acme https://api.acme.test/mcp --header "Authorization: Bearer abc""#))
        #expect((form.name, form.signIn, form.header, form.prefix, form.key) == ("acme", .key, "Authorization", "Bearer ", "abc"))
        let empty = try #require(address(#"claude mcp add -t http acme https://api.acme.test/mcp -H "X-Api-Key: <your-key>""#))
        #expect(empty.key.isEmpty && empty.signIn == .key && empty.header == "X-Api-Key" && empty.prefix.isEmpty)
        let several = try #require(address(
            #"codex mcp add acme --url=https://api.acme.test/mcp --header "X-Team: 7" --header="Authorization: Bearer abc""#
        ))
        #expect((several.url?.host, several.header, several.key) == ("api.acme.test", "Authorization", "abc"))
        #expect(several.build()?.secret == "abc\nX-Team: 7")
        let asksForKey = try #require(address(
            #"claude mcp add -t http acme https://api.acme.test/mcp -H "Authorization: Bearer <key>" -H "X-Team: 7" -H "Accept: text/plain""#
        ))
        #expect(asksForKey.key.isEmpty && asksForKey.otherHeaders == ["X-Team: 7"])
        // Only the key has a field to fill in.
        let blank = read(#"claude mcp add -t http acme https://api.acme.test/mcp -H "DD-API-KEY: abc" -H "DD-APPLICATION-KEY: <app-key>""#)
        guard case .unclear(let hint) = blank else { return #expect(Bool(false)) }
        #expect(hint.contains("DD-APPLICATION-KEY"))
    }

    @Test func talksToTheServerInsteadOfAPassThrough() throws {
        #expect(address("npx mcp-remote@latest https://mcp.example.com/mcp")?.url?.host == "mcp.example.com")
        // The old transport and other options need the program.
        #expect(servers("npx mcp-remote https://mcp.example.com/sse")?.connections.count == 1)
        #expect(servers("npx mcp-remote https://mcp.example.com/mcp 3334 --allow-http")?.connections.count == 1)
    }

    @Test func readsManyServers() throws {
        let found = try #require(servers(SampleStates.configuration))
        #expect(found.connections.map(\.config.name) == ["Filesystem", "Postgres", "Sentry"])
    }

    @Test(arguments: ["{oops", "comprar pão e leite", "https://github.com/acme/server", "documento.pdf do João", "zzzz"])
    func saysWhatToPasteInstead(_ text: String) {
        guard case .unclear(let hint) = read(text) else { return #expect(Bool(false)) }
        #expect(!hint.isEmpty)
    }

    @Test func aKeyInTheCommandIsPointedOut() throws {
        let found = try #require(servers("npx -y weather-mcp --api-key 8f3a91c2"))
        #expect(ConnectionWords.warning(try #require(found.connections.first).config.transport) != nil)
        let many = try #require(servers("API_KEY=sk-123 REGION= npx -y @acme/files '/Users/ana/Meus documentos' --read-only"))
        let review = ServerReview(many)
        #expect(review.items.first?.variables.map(\.name) == ["API_KEY", "REGION"])
        #expect(review.items.first?.connection.config.transport.commandLine?.contains("sk-123") == false)
    }

    @Test(arguments: ["", "  \n", "no", "g"])
    func waitsForMore(_ text: String) { #expect(read(text) == .nothing) }
}

@Suite struct PastedValuesTests {
    private func inputs(_ service: String) -> [CatalogEntry.Input] { SampleCatalog.entry(service).inputs }

    @Test func findsValuesAmongTheirNames() {
        let text = "App Credentials\nClient ID\n7184920365.8102937465\nClient Secret: 0a1b2c3d4e5f60718293a4b5c6d7e8f9\nSigning Secret"
        #expect(PastedValues.find(text, for: inputs("slack")) == [
            .clientID: "7184920365.8102937465", .clientSecret: "0a1b2c3d4e5f60718293a4b5c6d7e8f9",
        ])
        #expect(PastedValues.find("export TOKEN=\"github_pat_11ABCDEFG0aBcDeFgHiJkL\"", for: SampleCatalog.gitHubByToken.inputs)
            == [.token: "github_pat_11ABCDEFG0aBcDeFgHiJkL"])
        #expect(PastedValues.find("qualquer coisa", for: inputs("slack")).isEmpty)
    }

    @Test func readsTheFileOfTheClient() {
        let file = #"{"installed":{"client_id":"482913-abc.apps.googleusercontent.com","project_id":"nocthly","client_secret":"new-shape"}}"#
        #expect(PastedValues.find(file, for: inputs("gmail")) == [
            .clientID: "482913-abc.apps.googleusercontent.com", .clientSecret: "new-shape",
        ])
        #expect(!PastedValues.isForSites(file))
        #expect(PastedValues.isForSites(#"{"web":{"client_id":"1","client_secret":"2"}}"#))
    }
}

@Suite @MainActor struct ConnectionsScenesTests {
    @Test func everySceneHasAPlaceOfItsOwn() {
        let names = ConnectionsScenes.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("connections-") })
    }
}
