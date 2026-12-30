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
        public var isRequired: Bool
        public var id: Kind { kind }
        /// Show it in a secure field. Its value belongs in the keychain.
        public var isSecret: Bool { kind != .clientID }

        public init(kind: Kind, label: BilingualText, placeholder: String = "", isRequired: Bool = true) {
            self.kind = kind
            self.label = label
            self.placeholder = placeholder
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
    public var steps: [BilingualText]
    public var helpURL: URL
    /// SF Symbol to use when there is no glyph for `id`.
    public var symbol: String

    public init(
        id: String, name: String, summary: BilingualText, transport: ConnectionTransport, auth: ConnectionAuth,
        signIn: SignIn, inputs: [Input] = [], steps: [BilingualText] = [], helpURL: URL, symbol: String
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
        if case .oauthClient(_, let scopes) = auth {
            auth = .oauthClient(clientID: values[.clientID] ?? "", scopes: scopes)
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

    public init(connections: [NewConnection], problems: [String] = []) {
        self.connections = connections
        self.problems = problems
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
}

extension ConnectionManaging {
    public func catalog() -> [CatalogEntry] { [] }
    public func readImport(_ text: String) throws -> ConnectionImport { ConnectionImport(connections: []) }
}
