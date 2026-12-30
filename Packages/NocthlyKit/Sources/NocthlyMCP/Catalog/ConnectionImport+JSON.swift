import Foundation
import NocthlyCore

public enum ConnectionImportError: LocalizedError, Hashable, Sendable {
    case empty
    case invalidJSON
    case noServers
    /// Nothing usable. Holds what was wrong with each entry.
    case nothingUsable([String])

    public var errorDescription: String? {
        switch self {
        case .empty: L("Cole o JSON de configuração.", "Paste the configuration JSON.")
        case .invalidJSON:
            L("Isto não é um JSON válido. Confira aspas, vírgulas e chaves.",
              "This is not valid JSON. Check the quotes, commas and braces.")
        case .noServers:
            L("Não encontrei servidores. O JSON precisa ter \"mcpServers\".",
              "No servers found. The JSON needs \"mcpServers\".")
        case .nothingUsable(let problems): problems.joined(separator: "\n")
        }
    }
}

extension ConnectionImport {
    /// Reads `{"mcpServers": {...}}`, the same object under `servers`, or the bare map of servers. Comments and
    /// trailing commas are fine: people paste from documentation.
    public static func parse(_ text: String) throws -> ConnectionImport {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ConnectionImportError.empty }
        guard let root = document(text) else { throw ConnectionImportError.invalidJSON }
        guard let servers = servers(in: root), !servers.isEmpty else { throw ConnectionImportError.noServers }

        var connections: [NewConnection] = []
        var problems: [String] = []
        for (name, server) in servers.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
            do {
                var reader = ServerReader(name: name, server: server)
                connections.append(try reader.connection())
                problems += reader.problems
            } catch let problem as ServerReader.Problem {
                problems.append(problem.message)
            }
        }
        guard !connections.isEmpty else { throw ConnectionImportError.nothingUsable(problems) }
        return ConnectionImport(connections: connections, problems: problems)
    }

    private static func document(_ text: String) -> JSONValue? {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        // The second form is a snippet copied without its outer braces: "mcpServers": {...}
        for candidate in [text, "{\(text)}"] {
            if let value = try? decoder.decode(JSONValue.self, from: Data(candidate.utf8)), value.objectValue != nil {
                return value
            }
        }
        return nil
    }

    private static func servers(in root: JSONValue) -> [String: JSONValue]? {
        for container in [root, root["mcp"]].compactMap({ $0 }) {
            for key in ["mcpServers", "servers", "mcp_servers"] {
                if let servers = container[key]?.objectValue { return servers }
            }
        }
        guard let bare = root.objectValue else { return nil }
        let looksLikeServer = { (value: JSONValue) in
            value["command"] != nil || value["url"] != nil || value["serverUrl"] != nil || value["httpUrl"] != nil
        }
        if looksLikeServer(root) { return ["MCP": root] }
        let servers = bare.filter { looksLikeServer($0.value) }
        return servers.isEmpty ? nil : servers
    }
}

private struct ServerReader {
    struct Problem: Error { var message: String }

    let name: String
    let server: JSONValue
    var problems: [String] = []

    init(name: String, server: JSONValue) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.server = server
    }

    mutating func connection() throws -> NewConnection {
        guard server.objectValue != nil else {
            throw problem("a configuração precisa ser um objeto", "its configuration must be an object")
        }
        let isEnabled = server["disabled"]?.boolValue != true && server["enabled"]?.boolValue != false
        if let command = server["command"] {
            return NewConnection(config: ConnectionConfig(
                name: name, transport: try stdio(command), isEnabled: isEnabled
            ))
        }
        guard let address = (server["url"] ?? server["serverUrl"] ?? server["httpUrl"])?.stringValue else {
            throw problem("falta \"command\" ou \"url\"", "\"command\" or \"url\" is missing")
        }
        let kind = (server["type"] ?? server["transport"])?.stringValue?.lowercased()
        if kind == "sse" {
            throw problem(
                "usa o transporte SSE antigo, que não é aceito. Veja se o serviço tem um endereço Streamable HTTP",
                "it uses the old SSE transport, which is not supported. See if the service has a Streamable HTTP address"
            )
        }
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)),
            let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host?.isEmpty == false
        else { throw problem("o endereço \"\(address)\" não é válido", "the address \"\(address)\" is not valid") }

        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if query.contains(where: { $0.name.lowercased().contains(/key|token|secret|auth/) }) {
            note("a chave está no endereço, fora do Keychain. Se o serviço aceitar, use um cabeçalho",
                 "its key is in the address, outside the keychain. If the service allows it, use a header")
        }
        let (auth, secret) = try authentication(for: url)
        let entry = ConnectionCatalog.entry(for: url)
        return NewConnection(
            config: ConnectionConfig(
                name: name, catalogID: entry?.id, transport: .http(url: url), auth: auth, isEnabled: isEnabled
            ),
            secret: secret
        )
    }

    private mutating func stdio(_ value: JSONValue) throws -> ConnectionTransport {
        // Some apps accept the whole command line as an array.
        var words = value.arrayValue?.compactMap(\.stringValue) ?? [value.stringValue ?? ""]
        guard let command = words.first?.trimmingCharacters(in: .whitespaces), !command.isEmpty else {
            throw problem("\"command\" está vazio", "\"command\" is empty")
        }
        words.removeFirst()
        if let arguments = server["args"] {
            guard let list = arguments.arrayValue else {
                throw problem("\"args\" precisa ser uma lista", "\"args\" must be a list")
            }
            words += list.compactMap(plainText)
        }
        var environment: [String: String] = [:]
        for (key, value) in server["env"]?.objectValue ?? [:] {
            guard let text = plainText(value) else { continue }
            if isPlaceholder(text) {
                note("preencha a variável \(key)", "fill in the variable \(key)")
            } else {
                environment[key] = text
            }
        }
        if server["cwd"] != nil {
            note("a pasta de trabalho (\"cwd\") foi ignorada", "its working folder (\"cwd\") was ignored")
        }
        return .stdio(command: command, arguments: words, environment: environment)
    }

    private mutating func authentication(for url: URL) throws -> (ConnectionAuth, String?) {
        var headers = (server["headers"] ?? server["http_headers"])?.objectValue?.compactMapValues(plainText) ?? [:]
        // They describe the request, not the person.
        headers = headers.filter { !["accept", "content-type", "user-agent"].contains($0.key.lowercased()) }
        guard !headers.isEmpty else {
            // An OAuth client only acts when the server asks, so it also fits a server without sign-in.
            return (url.scheme?.lowercased() == "https" || LocalCertificate.isLoopback(url) ? .oauth : .none, nil)
        }
        let ranked = headers.sorted { first, second in
            let (isFirst, isSecond) = (first.key.lowercased() == "authorization", second.key.lowercased() == "authorization")
            return isFirst == isSecond ? first.key < second.key : isFirst
        }
        guard let (header, value) = ranked.first else { return (.none, nil) }
        if ranked.count > 1 {
            let ignored = ranked.dropFirst().map(\.key).joined(separator: ", ")
            note("só um cabeçalho por conexão; ignorei \(ignored)", "one header per connection; \(ignored) was ignored")
        }
        var prefix = ""
        var secret = value
        if let space = value.firstIndex(of: " "), ["bearer", "token", "basic", "apikey"].contains(value[..<space].lowercased()) {
            prefix = String(value[...space])
            secret = value[space...].trimmingCharacters(in: .whitespaces)
        }
        if secret.isEmpty || isPlaceholder(secret) {
            note("preencha o valor do cabeçalho \(header)", "fill in the value of the header \(header)")
            return (.header(name: header, prefix: prefix), nil)
        }
        return (.header(name: header, prefix: prefix), secret)
    }

    private func plainText(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): text
        case .int, .double, .bool: value.jsonString
        case .null, .array, .object: nil
        }
    }

    /// `${API_KEY}`, `${input:key}`, `<your-token>` and `YOUR_API_KEY` stand for something else.
    private func isPlaceholder(_ text: String) -> Bool {
        text.contains("${") || (text.hasPrefix("<") && text.hasSuffix(">"))
            || text.uppercased().hasPrefix("YOUR_") || text.uppercased().hasPrefix("YOUR-")
    }

    private mutating func note(_ portuguese: String, _ english: String) {
        problems.append(problem(portuguese, english).message)
    }

    private func problem(_ portuguese: String, _ english: String) -> Problem {
        Problem(message: L("\(name): \(portuguese).", "\(name): \(english)."))
    }
}
