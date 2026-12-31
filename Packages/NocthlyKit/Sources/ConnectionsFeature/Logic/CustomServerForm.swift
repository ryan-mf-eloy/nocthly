import Foundation
import NocthlyCore

/// A server that is not in the catalogue: an address on the web, or a program on this Mac.
nonisolated struct CustomServerForm: Equatable {
    enum Kind: Hashable, Sendable { case web, command }
    enum SignIn: Hashable, Sendable { case browser, key, open }
    enum Field: Hashable, Sendable { case address, client, header, key, command, variable(UUID) }

    struct Variable: Identifiable, Equatable {
        var id = UUID()
        var name = ""
        var value = ""
        /// What stands for a value that is already in the keychain.
        var saved: String?
    }

    let existing: ConnectionConfig?
    var kind = Kind.web
    var name = ""
    var address = ""
    var signIn = SignIn.browser
    var header = "Authorization"
    var prefix = "Bearer "
    var key = ""
    /// The other headers that came with the key, such as `X-Team: 7`. They have no field.
    var otherHeaders: [String] = []
    /// The person's own OAuth app, for servers that do not register one by themselves.
    var clientID = ""
    var clientSecret = ""
    /// The server said so: it does not register apps by itself.
    var needsClient = false
    var command = ""
    var variables: [Variable] = []
    /// What to ask the person's own OAuth app for, which has no field here.
    private var scopes: [String] = []

    init(existing: ConnectionConfig? = nil) {
        self.existing = existing
        guard let existing else { return }
        name = existing.name
        switch existing.transport {
        case .http(let url):
            address = url.absoluteString
        case .stdio(_, _, let environment):
            kind = .command
            command = existing.transport.commandLine ?? ""
            variables = environment.sorted { $0.key < $1.key }.map { Variable(name: $0.key, saved: $0.value) }
        }
        switch existing.auth {
        case .none: signIn = .open
        case .oauth: signIn = .browser
        case .oauthClient(let id, let scopes):
            signIn = .browser
            clientID = id
            self.scopes = scopes
        case .header(let name, let prefix):
            signIn = .key
            header = name
            self.prefix = prefix
        }
    }

    // MARK: Reading

    /// The address, with the scheme people leave out.
    var url: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let isHere = ["localhost", "127.0.0.1", "[::1]"].contains { text.lowercased().hasPrefix($0) }
        guard let url = URL(string: text.contains("://") ? text : (isHere ? "http://" : "https://") + text),
            let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = url.host, !host.isEmpty, url.user == nil, url.fragment == nil
        else { return nil }
        return url
    }

    var words: ShellWords? { ShellWords(command) }

    /// The person's name for it, or one taken from the address or the command.
    var finalName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? suggestedName : typed
    }

    var suggestedName: String {
        switch kind {
        case .web: Self.name(ofHost: url?.host ?? "")
        case .command: Self.name(of: words)
        }
    }

    /// `mcp.example.com` → `Example`.
    static func name(ofHost host: String) -> String {
        if host.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" }) { return host }
        var labels = host.split(separator: ".").map(String.init)
        if labels.count > 1 { labels.removeLast() }
        while labels.count > 1, ["mcp", "api", "www", "server"].contains(labels[0].lowercased()) { labels.removeFirst() }
        // The "co" of "example.co.uk" says nothing.
        if labels.count > 1, labels[labels.count - 1].count <= 3 { labels.removeLast() }
        return capitalized(labels.last ?? "")
    }

    /// `npx -y @scope/server-filesystem ~/Documents` → `Filesystem`.
    static func name(of words: ShellWords?) -> String {
        guard let words else { return "" }
        let runners: Set<String> = ["npx", "uvx", "bunx", "pnpm", "yarn", "node", "bun", "deno", "python", "python3", "uv", "docker"]
        let program = words.command.split(separator: "/").last.map(String.init) ?? words.command
        var word = program
        if runners.contains(program.lowercased()) {
            let skipped: Set<String> = ["run", "exec", "dlx", "tool"]
            word = words.arguments.first { !$0.hasPrefix("-") && !skipped.contains($0) } ?? program
        }
        word = word.split(separator: "/").last.map(String.init) ?? word
        if let version = word.lastIndex(of: "@"), version > word.startIndex { word = String(word[..<version]) }
        for ending in [".js", ".mjs", ".ts", ".py", ".sh"] where word.hasSuffix(ending) { word.removeLast(ending.count) }
        let parts = word.split(whereSeparator: { "-_.".contains($0) }).map(String.init)
        let telling = parts.filter { !["mcp", "server"].contains($0.lowercased()) }
        return capitalized((telling.isEmpty ? parts : telling).joined(separator: " "))
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return "" }
        return first.uppercased() + text.dropFirst()
    }

    // MARK: Checking

    var problems: [Field: String] { kind == .web ? webProblems : commandProblems }

    private var webProblems: [Field: String] {
        var problems: [Field: String] = [:]
        if url == nil {
            problems[.address] = L("Use um endereço como https://exemplo.com/mcp.", "Use an address like https://example.com/mcp.")
        }
        if signIn == .browser, trimmed(clientID).isEmpty, !trimmed(clientSecret).isEmpty {
            problems[.client] = L("O segredo precisa do ID.", "The secret needs its ID.")
        }
        guard signIn == .key else { return problems }
        if !Self.isHeader(header) { problems[.header] = L("Nome inválido.", "Invalid name.") }
        if trimmed(key).isEmpty, !keepsKey {
            problems[.key] = L("Cole a chave do serviço.", "Paste the service's key.")
        }
        return problems
    }

    private var commandProblems: [Field: String] {
        var problems: [Field: String] = [:]
        if words == nil {
            let isEmpty = command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            problems[.command] = isEmpty
                ? L("Cole o comando que inicia o servidor.", "Paste the command that starts the server.")
                : L("Falta o comando, ou fechar uma aspa.", "The command or a closing quote is missing.")
        }
        var seen: Set<String> = []
        for variable in filledVariables {
            let name = variable.name.trimmingCharacters(in: .whitespaces)
            if !ShellWords.isVariableName(name) {
                problems[.variable(variable.id)] = L("Use só letras, números e _.", "Use only letters, numbers and _.")
            } else if !seen.insert(name).inserted {
                problems[.variable(variable.id)] = L("Este nome já está na lista.", "This name is already on the list.")
            }
        }
        return problems
    }

    /// The saved key goes on being used while the server is the same.
    var keepsKey: Bool { if case .header = existing?.auth { isSameServer } else { false } }
    var keepsClientSecret: Bool { if case .oauthClient = existing?.auth { isSameServer } else { false } }

    private var isSameServer: Bool {
        guard let existing, case .http(let old) = existing.transport, let url else { return false }
        return old.host?.lowercased() == url.host?.lowercased() && old.port == url.port
            && old.scheme?.lowercased() == url.scheme?.lowercased()
    }

    private var filledVariables: [Variable] {
        variables.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty || !$0.value.isEmpty }
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func isHeader(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }
    }

    // MARK: Result

    /// `nil` while something is wrong.
    func build() -> NewConnection? {
        guard problems.isEmpty, let transport else { return nil }
        var config = existing ?? ConnectionConfig(name: finalName, transport: transport)
        config.name = finalName
        config.transport = transport
        config.auth = auth
        config.isEnabled = true
        return NewConnection(config: config, secret: secret)
    }

    /// `nil` keeps what is saved, and an empty one deletes it. A key must not be sent as the secret of an OAuth app.
    private var secret: String? {
        let (typed, isKept) = switch auth {
        case .header: (trimmed(key), keepsKey)
        case .oauthClient: (trimmed(clientSecret), keepsClientSecret)
        case .none, .oauth: ("", false)
        }
        if case .header = auth, !typed.isEmpty { return HeaderKey(key: typed, others: otherHeaders).secret }
        if !typed.isEmpty { return typed }
        return switch existing?.auth {
        case .header, .oauthClient: isKept ? nil : ""
        case .none?, .oauth, nil: nil
        }
    }

    private var transport: ConnectionTransport? {
        guard kind == .command else { return url.map { .http(url: $0) } }
        guard let words else { return nil }
        var environment = Dictionary(words.variables.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
        for variable in filledVariables {
            let name = variable.name.trimmingCharacters(in: .whitespaces)
            environment[name] = variable.value.isEmpty ? variable.saved ?? "" : variable.value
        }
        return .stdio(command: words.command, arguments: words.arguments, environment: environment)
    }

    private var auth: ConnectionAuth {
        guard kind == .web else { return .none }
        return switch signIn {
        case .open: .none
        case .browser: trimmed(clientID).isEmpty ? .oauth : .oauthClient(clientID: trimmed(clientID), scopes: scopes)
        case .key: .header(name: header, prefix: prefix)
        }
    }
}
