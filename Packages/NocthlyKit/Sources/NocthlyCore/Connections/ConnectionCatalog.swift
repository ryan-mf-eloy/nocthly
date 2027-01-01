import Foundation

/// A text in both interface languages, for data that outlives a language change.
public struct BilingualText: Hashable, Sendable {
    public var portuguese: String
    public var english: String

    public init(_ portuguese: String, _ english: String) {
        self.portuguese = portuguese
        self.english = english
    }

    /// The text in the current language.
    public var text: String { L(portuguese, english) }
}

/// A service Nocthly knows how to connect to.
public struct CatalogEntry: Hashable, Identifiable, Sendable {
    public enum SignIn: String, Hashable, Sendable {
        /// The browser opens and the person signs in. Nothing to fill in.
        case oneClick
        /// The person registers an OAuth client at the service first.
        case ownClient
        /// The person pastes a key or token.
        case token
    }

    /// Something the person has to supply.
    public struct Input: Hashable, Identifiable, Sendable {
        public enum Kind: String, Hashable, Sendable { case clientID, clientSecret, token }
        public var kind: Kind
        public var label: BilingualText
        public var placeholder: String
        /// What the service's values look like, as a regular expression, to know one when it is pasted. Empty when they
        /// have no shape of their own.
        public var pattern: String
        public var isRequired: Bool
        public var id: Kind { kind }
        /// Show it in a secure field. Its value belongs in the keychain.
        public var isSecret: Bool { kind != .clientID }

        public init(
            kind: Kind, label: BilingualText, placeholder: String = "", pattern: String = "", isRequired: Bool = true
        ) {
            self.kind = kind
            self.label = label
            self.placeholder = placeholder
            self.pattern = pattern
            self.isRequired = isRequired
        }
    }

    /// Also the glyph id, e.g. "notion" or "google-calendar".
    public var id: String
    public var name: String
    public var summary: BilingualText
    public var transport: ConnectionTransport
    public var auth: ConnectionAuth
    public var signIn: SignIn
    public var inputs: [Input]
    /// What to do at the service before connecting. Empty for one-click services.
    public var steps: [SetupStep]
    public var helpURL: URL
    /// SF Symbol to use when there is no glyph for `id`.
    public var symbol: String
    /// Other ways to sign in to the same service, each as this entry would be with only that way.
    public var ways: [CatalogEntry]
    /// It runs on this Mac once for each vault, at ports that the person chooses.
    public var isPerVault: Bool

    public init(
        id: String, name: String, summary: BilingualText, transport: ConnectionTransport, auth: ConnectionAuth,
        signIn: SignIn, inputs: [Input] = [], steps: [SetupStep] = [], helpURL: URL, symbol: String, ways: [CatalogEntry] = [],
        isPerVault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.transport = transport
        self.auth = auth
        self.signIn = signIn
        self.inputs = inputs
        self.steps = steps
        self.helpURL = helpURL
        self.symbol = symbol
        self.ways = ways
        self.isPerVault = isPerVault
    }

    /// Whether this is where the service is. Only the port of one that runs on this Mac can be another.
    public func isAt(_ other: ConnectionTransport) -> Bool {
        if transport == other || ways.contains(where: { $0.transport == other }) { return true }
        guard isPerVault, case .http(let known) = transport, case .http(let url) = other else { return false }
        return url.port != nil && Self.place(known) == Self.place(url)
    }

    private static func place(_ url: URL) -> URLComponents? {
        var place = URLComponents(url: url, resolvingAgainstBaseURL: false)
        place?.port = nil
        return place
    }

    /// The same place with another port.
    public func transport(port: Int?) -> ConnectionTransport {
        guard isPerVault, let port, case .http(let url) = transport, var place = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return transport }
        place.port = port
        return place.url.map { .http(url: $0) } ?? transport
    }

    /// The way a connection signs in, which may be another one than the first.
    public func way(of auth: ConnectionAuth) -> CatalogEntry {
        ([self] + ways).first { way in
            switch (way.auth, auth) {
            case (.oauth, .oauth), (.oauthClient, .oauthClient), (.header, .header), (.none, .none): true
            default: false
            }
        } ?? self
    }

    /// Whether the OAuth client made for one also works for the other: both are made on the same page.
    public func sharesClient(with other: CatalogEntry) -> Bool {
        signIn == .ownClient && other.signIn == .ownClient && steps.first?.page?.url == other.steps.first?.page?.url
    }

    public struct MissingInput: LocalizedError, Hashable, Sendable {
        public var input: Input
        public var errorDescription: String? {
            L("Preencha o campo \(input.label.portuguese).", "Fill in \(input.label.english).")
        }
    }

    /// The connection to save, from what the person filled in.
    public func newConnection(_ values: [Input.Kind: String] = [:]) throws -> NewConnection {
        let values = values.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for input in inputs where input.isRequired && (values[input.kind] ?? "").isEmpty {
            throw MissingInput(input: input)
        }
        var auth = auth
        var secret = values[.token]
        if case .oauthClient(let shipped, let scopes) = auth {
            auth = .oauthClient(clientID: values[.clientID] ?? shipped, scopes: scopes)
            secret = values[.clientSecret]
        }
        return NewConnection(
            config: ConnectionConfig(name: name, catalogID: id, transport: transport, auth: auth),
            secret: secret.flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

/// A connection that is not saved yet, with the secret that goes to the keychain.
/// Pass both to `ConnectionManaging.save(_:secret:)`.
public struct NewConnection: Hashable, Identifiable, Sendable {
    public var config: ConnectionConfig
    public var secret: String?
    public var id: UUID { config.id }

    public init(config: ConnectionConfig, secret: String? = nil) {
        self.config = config
        self.secret = secret
    }
}

/// The outcome of reading the `mcpServers` JSON other apps use.
public struct ConnectionImport: Hashable, Sendable {
    public var connections: [NewConnection]
    /// Entries that could not be read, or were read in part, explained for the person.
    public var problems: [String]
    /// Names of the variables whose values the text leaves for the person to fill in, such as `<your-key>`. A header
    /// that waits for its key has no secret instead.
    public var missing: [NewConnection.ID: [String]]

    public init(connections: [NewConnection], problems: [String] = [], missing: [NewConnection.ID: [String]] = [:]) {
        self.connections = connections
        self.problems = problems
        self.missing = missing
    }
}

extension ConnectionTransport {
    /// The command a stdio server runs on this Mac. Show it and ask before saving the connection.
    public var commandLine: String? {
        guard case .stdio(let command, let arguments, _) = self else { return nil }
        let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./:=@%+,~"))
        return ([command] + arguments).map { word in
            !word.isEmpty && word.unicodeScalars.allSatisfy(plain.contains)
                ? word : "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")
    }

    /// Whether a key seems to be written in the address or in the command's arguments. Those are kept as plain text
    /// with the connection, while a header's key and a program's variables go to the keychain. Only to warn: it reads
    /// the names around the values, so it can be wrong both ways.
    public var showsKey: Bool {
        switch self {
        case .http(let url):
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).contains {
                $0.name.lowercased().contains(/key|token|secret|auth/)
            }
        case .stdio(_, let arguments, _):
            zip(arguments, arguments.dropFirst() + [""]).contains { argument, next in
                // --api-key=abc, API_KEY=abc, https://host/mcp?token=abc, "X-Api-Key: abc"
                let marks = argument.indices.filter { "=:".contains(argument[$0]) }
                if !marks.isEmpty {
                    return marks.contains {
                        Self.isKeyName(argument[..<$0]) && Self.isKeyValue(argument[argument.index(after: $0)...])
                    }
                }
                // --api-key abc
                return argument.hasPrefix("-") && Self.isKeyName(argument[...])
                    && !next.hasPrefix("-") && Self.isKeyValue(next[...])
            }
        }
    }

    /// By its last word.
    private static func isKeyName(_ text: Substring) -> Bool {
        let last = text.split { !$0.isLetter && !$0.isNumber }.last?.lowercased() ?? ""
        return last.contains(/(key|token|secret|password)$/) || ["auth", "authorization", "pat"].contains(last)
    }

    /// `${API_KEY}`, `<your-key>` and `YOUR_API_KEY` stand for something else.
    private static func isKeyValue(_ text: Substring) -> Bool {
        let value = text.trimmingCharacters(in: .whitespaces)
        return !value.isEmpty && !isPlaceholder(value)
    }

    public static func isPlaceholder(_ text: String) -> Bool {
        text.contains("${") || (text.hasPrefix("<") && text.hasSuffix(">"))
            || text.uppercased().hasPrefix("YOUR_") || text.uppercased().hasPrefix("YOUR-")
    }
}

extension ConnectionManaging {
    public func catalog() -> [CatalogEntry] { [] }
    public func readImport(_ text: String) throws -> ConnectionImport { ConnectionImport(connections: []) }
    public func save(_ config: ConnectionConfig, clientOf other: UUID) async throws { try await save(config, secret: nil) }

    public func setPolicy(_ policy: ToolPolicy, for tool: String, of connectionID: UUID) async throws {
        guard var config = await currentStates().first(where: { $0.id == connectionID })?.config else { return }
        config.policies[tool] = policy
        try await save(config, secret: nil)
    }
}
