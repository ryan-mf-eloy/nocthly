import Foundation
import NocthlyCore

/// What a service of the catalogue asks for before it can be connected.
nonisolated struct SetupForm: Equatable {
    /// The way of signing in that is being filled in.
    private(set) var entry: CatalogEntry
    /// The connection being changed. Its secrets stay as they are when their fields are left empty.
    private(set) var existing: ConnectionConfig?
    /// The service's name, with a number when there is another account of it.
    let name: String
    private var values: [CatalogEntry.Input.Kind: String] = [:]
    /// The vault, and where it is, for a service that runs once for each.
    var vault: String?
    var port = ""

    init(entry: CatalogEntry, existing: ConnectionConfig? = nil, takenNames: Set<String> = []) {
        self.entry = entry
        self.existing = existing
        var name = entry.name
        var number = 2
        while takenNames.contains(name) {
            name = "\(entry.name) \(number)"
            number += 1
        }
        self.name = existing?.name ?? name
        if entry.isPerVault, case .http(let url) = existing?.transport { port = url.port.map(String.init) ?? "" }
        if case .oauthClient(let clientID, _) = existing?.auth { values[.clientID] = clientID }
    }

    /// The connection that this vault has already.
    mutating func take(_ config: ConnectionConfig) { existing = config }

    /// Another way of signing in to the same service.
    mutating func use(_ way: CatalogEntry) {
        entry = way
        values = [:]
    }

    /// What is in a field, as typed.
    subscript(kind: CatalogEntry.Input.Kind) -> String {
        get { values[kind] ?? "" }
        set { values[kind] = newValue }
    }

    func value(_ kind: CatalogEntry.Input.Kind) -> String {
        self[kind].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the value in the keychain goes on being used.
    func isKept(_ input: CatalogEntry.Input) -> Bool { existing != nil && input.isSecret && value(input.kind).isEmpty }

    func problem(_ input: CatalogEntry.Input) -> String? {
        let value = value(input.kind)
        if value.isEmpty {
            return input.isRequired && !isKept(input) ? L("Falta preencher.", "This is missing.") : nil
        }
        // Keys never have spaces: a paste that brought more than the key would only fail later, at the service.
        return value.contains(where: \.isWhitespace) ? L("Cole só o valor, sem espaços.", "Paste only the value, without spaces.") : nil
    }

    var problems: [CatalogEntry.Input.Kind: String] {
        entry.inputs.reduce(into: [:]) { $0[$1.kind] = problem($1) }
    }

    /// Another connection with the app the person made for `lender`. Its secret goes from one to the other where they are kept.
    func build(with lender: ConnectionConfig) -> NewConnection {
        var auth = entry.auth
        if case .oauthClient(let client, let known) = lender.auth, case .oauthClient(_, let scopes) = auth {
            auth = .oauthClient(clientID: client, scopes: lender.catalogID == entry.id ? known : scopes)
        }
        return NewConnection(config: ConnectionConfig(name: name, catalogID: entry.id, transport: entry.transport, auth: auth))
    }

    /// `nil` while something is missing.
    func build() -> NewConnection? {
        guard problems.isEmpty else { return nil }
        guard var config = existing else {
            var connection = try? entry.newConnection(values)
            connection?.config.name = name
            connection?.config.transport = entry.transport(port: Int(port))
            connection?.config.account = vault
            return connection
        }
        var secret = value(.token)
        if case .oauthClient(_, let scopes) = config.auth {
            config.auth = .oauthClient(clientID: value(.clientID), scopes: scopes)
            secret = value(.clientSecret)
        }
        if entry.isPerVault, let port = Int(port) { config.transport = entry.transport(port: port) }
        if let vault { config.account = vault }
        config.isEnabled = true
        return NewConnection(config: config, secret: secret.isEmpty ? nil : secret)
    }
}
