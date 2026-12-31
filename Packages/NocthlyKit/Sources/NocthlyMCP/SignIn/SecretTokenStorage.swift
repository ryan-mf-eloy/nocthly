import Foundation
import MCP
import NocthlyCore

/// Keeps the OAuth tokens of one connection in the keychain, in one item.
actor SecretTokenStorage: OAuthTokenStorage {
    private let secrets: any SecretStore
    private let key: String
    private var isClosed = false

    init(secrets: any SecretStore, connectionID: UUID) {
        self.secrets = secrets
        key = SecretKey.tokens(connectionID)
    }

    /// From now on nothing is kept. A refresh still on its way must not bring back tokens that were deleted.
    func close() { isClosed = true }

    func load(for resource: URL) throws -> OAuthAccessToken? {
        try all()[resource.absoluteString]
    }

    func save(_ token: OAuthAccessToken, for resource: URL) throws {
        var tokens = try all()
        tokens[resource.absoluteString] = token
        try write(tokens)
    }

    func clear(for resource: URL) throws {
        var tokens = try all()
        guard tokens.removeValue(forKey: resource.absoluteString) != nil else { return }
        try write(tokens)
    }

    private func all() throws -> [String: OAuthAccessToken] {
        guard let text = try secrets.secret(for: key) else { return [:] }
        // An item written by another version is as good as no token: the person signs in again.
        return (try? JSONDecoder().decode([String: OAuthAccessToken].self, from: Data(text.utf8))) ?? [:]
    }

    private func write(_ tokens: [String: OAuthAccessToken]) throws {
        guard !isClosed else { return }
        let text = tokens.isEmpty ? nil : String(decoding: try JSONEncoder().encode(tokens), as: UTF8.self)
        try secrets.setSecret(text, for: key)
    }
}

/// The keychain items of a connection.
enum SecretKey {
    static func secret(_ id: UUID) -> String { "connection.\(id.uuidString).secret" }
    static func tokens(_ id: UUID) -> String { "connection.\(id.uuidString).oauth" }
    static func environment(_ id: UUID) -> String { "connection.\(id.uuidString).environment" }
    static func certificate(_ id: UUID) -> String { "connection.\(id.uuidString).certificate" }

    static func all(_ id: UUID) -> [String] { [secret(id), tokens(id), environment(id), certificate(id)] }
}
