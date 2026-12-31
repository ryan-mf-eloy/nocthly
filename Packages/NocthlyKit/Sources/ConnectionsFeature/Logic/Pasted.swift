import Foundation
import NocthlyCore

/// What the text in the field is, as far as it can be told without going anywhere.
nonisolated enum Pasted: Equatable {
    case nothing
    /// A service of the catalogue, by its address or its name.
    case service(CatalogEntry)
    /// A server on the web that nobody here knows.
    case address(CustomServerForm)
    /// A command, or the servers of a configuration.
    case servers(ConnectionImport)
    /// Says what to paste instead.
    case unclear(String)

    var isUnderstood: Bool {
        switch self {
        case .nothing, .unclear: false
        case .service, .address, .servers: true
        }
    }
}

/// Reads whatever people copy from the documentation of a server: its address, the command that starts it, the
/// command that adds it to another app, or the JSON of its configuration.
nonisolated struct PasteReader {
    let catalog: [CatalogEntry]
    let json: (String) throws -> ConnectionImport

    func read(_ text: String) -> Pasted {
        let text = Self.cleaned(text)
        guard !text.isEmpty else { return .nothing }
        if Self.isJSON(text) { return configuration(text) }
        if let found = command(text) { return found }
        if let found = address(text) { return found }
        return named(text)
    }

    // MARK: Text

    /// Without the fences, the prompt and the curly quotes of the page it came from.
    static func cleaned(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = text.range(of: "```") {
            let rest = text[open.upperBound...]
            let inside = rest[..<(rest.range(of: "```")?.lowerBound ?? rest.endIndex)]
            // The word after the first fence is the language.
            text = inside.firstIndex(where: \.isNewline).map { String(inside[$0...]) } ?? String(inside)
        }
        for (curly, straight) in [("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2018}", "'"), ("\u{2019}", "'")] {
            text = text.replacingOccurrences(of: curly, with: straight)
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "`").union(.whitespacesAndNewlines))
        return text.hasPrefix("$ ") ? String(text.dropFirst(2)) : text
    }

    private static func isJSON(_ text: String) -> Bool { text.hasPrefix("{") || (text.hasPrefix("\"") && text.contains("{")) }

    private func configuration(_ text: String) -> Pasted {
        do {
            var found = try json(text)
            found.connections = found.connections.map(tidied)
            guard !found.connections.isEmpty else { return .unclear(found.problems.first ?? Self.hint) }
            return found.connections.count == 1 && found.problems.isEmpty ? single(found.connections[0]) ?? .servers(found) : .servers(found)
        } catch {
            return .unclear(error.localizedDescription)
        }
    }

    /// A server of the catalogue that needs nothing but a click is that service, whoever wrote the file.
    private func known(_ connection: NewConnection) -> CatalogEntry? {
        catalog.first { $0.id == connection.config.catalogID && $0.signIn == .oneClick && connection.config.auth == .oauth }
    }

    /// One server on the web needs no more than its address does.
    private func single(_ connection: NewConnection) -> Pasted? {
        if let entry = known(connection) { return .service(entry) }
        guard case .http(let url) = connection.config.transport else { return nil }
        var form = CustomServerForm()
        (form.address, form.name) = (url.absoluteString, connection.config.name)
        switch connection.config.auth {
        case .none: form.signIn = .open
        case .oauth: form.signIn = .browser
        case .oauthClient(let id, _): form.clientID = id
        case .header(let name, let prefix):
            let key = HeaderKey(connection.secret)
            (form.signIn, form.header, form.prefix, form.key, form.otherHeaders) = (.key, name, prefix, key.key, key.others)
        }
        return .address(form)
    }

    /// `mcp-remote` is a program that only passes on what a web server says. Nocthly talks to the server itself.
    private func tidied(_ connection: NewConnection) -> NewConnection {
        guard case .stdio(_, let arguments, let environment) = connection.config.transport, environment.isEmpty,
            let start = arguments.firstIndex(where: { $0 == "mcp-remote" || $0.hasPrefix("mcp-remote@") }), start + 2 == arguments.count,
            case .address(let form)? = address(arguments[start + 1], isAsTyped: true), var direct = form.build()
        else { return connection }
        let entry = entry(at: form.url)
        // The old transport needs the program, unless the service is known to have the new one.
        guard entry != nil || form.url?.lastPathComponent != "sse" else { return connection }
        direct.config.name = entry?.name ?? connection.config.name
        if let entry {
            // A program is given a key. An app to sign in with has its own guide.
            let way = entry.ways.first { $0.signIn == .token } ?? entry
            (direct.config.catalogID, direct.config.transport, direct.config.auth) = (entry.id, entry.transport, way.auth)
        }
        return direct
    }

    // MARK: Addresses

    private func address(_ text: String, isAsTyped: Bool = false) -> Pasted? {
        guard !text.contains(where: \.isWhitespace) else { return nil }
        var form = CustomServerForm()
        form.address = text
        guard let url = form.url, let host = url.host?.lowercased(), text.contains("://") || Self.isHost(host) else { return nil }
        if !isAsTyped {
            if let entry = entry(at: url) { return .service(entry) }
            // The page of a project says how to run it, but is not where it answers.
            if ["github.com", "www.npmjs.com", "npmjs.com", "pypi.org"].contains(host), url.pathComponents.count > 2 {
                return .unclear(L("Nessa página, copie o comando ou o JSON.", "On that page, copy the command or the JSON."))
            }
            let isRoot = url.path.isEmpty || url.path == "/"
            // A GitLab of the company's own answers at the same path as gitlab.com.
            if isRoot, host.split(separator: ".").contains("gitlab"), !["gitlab.com", "www.gitlab.com"].contains(host) {
                form.address = url.absoluteString + (url.path.isEmpty ? "/" : "") + "api/v4/mcp"
                return .address(form)
            }
            if isRoot, let entry = catalog.first(where: { host.split(separator: ".").contains(Substring($0.id)) }) {
                return .service(entry)
            }
        }
        // Outside this Mac, macOS and OAuth only accept encrypted addresses.
        if url.scheme?.lowercased() == "http", !Self.isLocal(host) { form.signIn = .open }
        return .address(form)
    }

    private func entry(at url: URL?) -> CatalogEntry? {
        guard let url else { return nil }
        return catalog.first {
            guard case .http(let known) = $0.transport else { return false }
            return known.host == url.host?.lowercased() && known.port == url.port
        }
    }

    static func isLocal(_ host: String) -> Bool { ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) }

    private static func isHost(_ host: String) -> Bool {
        if isLocal(host) { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, let last = labels.last, last.count > 1, labels.allSatisfy({ !$0.isEmpty }) else { return false }
        return last.allSatisfy(\.isLetter) && !["js", "ts", "py", "sh", "mjs", "json"].contains(last)
    }

    // MARK: Commands

    private static let runners: Set<String> = [
        "npx", "npm", "pnpm", "yarn", "bunx", "bun", "deno", "node", "uvx", "uv", "pipx", "python", "python3", "docker", "podman", "go", "cargo",
        "sh", "bash", "zsh",
    ]

    private func command(_ text: String) -> Pasted? {
        guard let words = ShellWords(text) else { return nil }
        if let added = added(words) { return added }
        let isProgram = Self.runners.contains(words.command) && !words.arguments.isEmpty
            || words.command.hasPrefix("/") || words.command.hasPrefix("~/") || words.command.hasPrefix("./")
            || !words.variables.isEmpty || words.arguments.contains { $0.hasPrefix("-") }
        return isProgram ? server(CustomServerForm.name(of: words), words) : nil
    }

    private func server(_ name: String, _ words: ShellWords) -> Pasted {
        var environment: [String: String] = [:]
        var missing: [String] = []
        for variable in words.variables {
            if variable.value.isEmpty || ConnectionTransport.isPlaceholder(variable.value) {
                missing.append(variable.name)
            } else {
                environment[variable.name] = variable.value
            }
        }
        let connection = tidied(NewConnection(config: ConnectionConfig(
            name: name, transport: .stdio(command: words.command, arguments: words.arguments, environment: environment)
        )))
        return single(connection) ?? .servers(ConnectionImport(connections: [connection], missing: missing.isEmpty ? [:] : [connection.id: missing]))
    }

    /// `claude mcp add …`, `codex mcp add …`, `gemini mcp add …`: the same server, said to another app.
    private func added(_ words: ShellWords) -> Pasted? {
        var words = words.arguments[...]
        guard words.popFirst() == "mcp", let verb = words.popFirst(), ["add", "add-json"].contains(verb) else { return nil }
        var names: [String] = []
        var headers: [String] = []
        var variables: [ShellWords.Variable] = []
        var program: [String] = []
        let withValue: Set<String> = ["-t", "--transport", "-s", "--scope", "--client-id", "--callback-port", "--bearer-token-env-var"]
        while var word = words.popFirst() {
            // `--env=NAME=value` is `--env NAME=value`.
            if let equals = word.firstIndex(of: "="), withValue.union(["--env", "--header", "--url"]).contains(String(word[..<equals])) {
                words.insert(String(word[word.index(after: equals)...]), at: words.startIndex)
                word = String(word[..<equals])
            }
            switch word {
            case "--":
                program = Array(words)
                words = []
            case "-e", "--env":
                while let next = words.first, let equals = next.firstIndex(of: "="), ShellWords.isVariableName(next[..<equals]) {
                    variables.append(.init(name: String(next[..<equals]), value: String(next[next.index(after: equals)...])))
                    words.removeFirst()
                }
            case "-H", "--header": headers += words.popFirst().map { [$0] } ?? []
            case "--url": names += words.popFirst().map { [$0] } ?? []
            case _ where withValue.contains(word): words = words.dropFirst()
            case _ where word.hasPrefix("-"): break
            default:
                names.append(word)
                // A command without the two dashes: what follows belongs to it.
                if names.count == 2, verb == "add", !word.contains("://") {
                    program = [names.removeLast()] + words
                    words = []
                }
            }
        }
        guard let name = names.first else { return nil }
        if verb == "add-json" { return names.count == 2 ? configuration("{\"\(name)\": \(names[1])}") : nil }
        if let command = program.first, !command.isEmpty {
            // Already taken apart: a path with spaces is one word.
            return server(name, ShellWords(command: command, arguments: Array(program.dropFirst()), variables: variables))
        }
        guard names.count == 2 else { return nil }
        return site(name, names[1], headers)
    }

    private struct Header {
        var name: String
        var value: String

        init?(_ text: String) {
            guard let colon = text.firstIndex(of: ":") else { return nil }
            name = text[..<colon].trimmingCharacters(in: .whitespaces)
            value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }

        var isBlank: Bool { value.isEmpty || ConnectionTransport.isPlaceholder(value) }
    }

    private func site(_ name: String, _ text: String, _ headers: [String]) -> Pasted? {
        guard let found = address(text) else { return nil }
        // Some describe the request, not the person, and Nocthly writes those itself.
        let headers = headers.compactMap(Header.init).filter { !["accept", "content-type", "user-agent"].contains($0.name.lowercased()) }
        guard let main = headers.firstIndex(where: { $0.name.lowercased() == "authorization" }) ?? headers.indices.first else {
            guard case .address(var form) = found else { return found }
            form.name = name
            return .address(form)
        }
        // With a key of their own even a known service is reached as they say.
        guard case .address(var form)? = address(text, isAsTyped: true) else { return nil }
        // There is a field for one value that is not filled in, and it is the key's.
        var others = headers
        let header = others.remove(at: main)
        if let blank = others.first(where: \.isBlank) {
            return .unclear(L("Preencha \(revealed(blank.name)) antes de colar.", "Fill in \(revealed(blank.name)) before pasting."))
        }
        form.otherHeaders = others.map { "\($0.name): \($0.value)" }
        (form.name, form.signIn, form.header) = (name, .key, header.name)
        let parts = header.value.split(separator: " ", maxSplits: 1).map(String.init)
        form.prefix = parts.count == 2 ? parts[0] + " " : ""
        form.key = parts.last.flatMap { ConnectionTransport.isPlaceholder($0) ? nil : $0 } ?? ""
        return .address(form)
    }

    // MARK: Names

    static var hint: String { L("Cole o endereço ou o comando do servidor.", "Paste the server's address or its command.") }

    private func named(_ text: String) -> Pasted {
        let words = Self.folded(text)
        guard words.count > 2 else { return .nothing }
        let found = catalog.first { names(of: $0).contains(words) } ?? catalog.first { names(of: $0).contains { $0.hasPrefix(words) } }
        return found.map(Pasted.service) ?? .unclear(Self.hint)
    }

    /// The whole name and each word of it, and what people call it in both languages.
    private func names(of entry: CatalogEntry) -> [String] {
        let others = ["gmail": ["e-mail"], "google-calendar": ["agenda"], "vidiq": ["youtube"], "posthog": ["analytics"], "superhuman": ["mail"]][entry.id] ?? []
        let name = Self.folded(entry.name)
        return [name] + name.split(separator: " ").map(String.init).filter { $0 != "google" } + others
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
