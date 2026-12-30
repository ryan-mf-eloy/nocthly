import Foundation
import NocthlyCore

/// What makes a connection acceptable.
enum ConnectionRules {
    static func validate(_ config: ConnectionConfig) throws {
        guard !config.name.isEmpty else { throw ConnectionError.invalidName }
        switch config.transport {
        case .stdio(let command, _, _):
            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { throw ConnectionError.missingCommand }
        case .http(let url):
            guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), let host = url.host,
                !host.isEmpty, url.user == nil, url.fragment == nil
            else { throw ConnectionError.invalidAddress }
            switch config.auth {
            case .none:
                break
            case .header(let name, let prefix):
                guard isHeaderName(name), !prefix.contains(where: \.isNewline) else { throw ConnectionError.missingSecret }
                guard scheme == "https" || isLocalNetwork(host) else { throw ConnectionError.insecureAddress }
            case .oauth, .oauthClient:
                guard scheme == "https" || LocalCertificate.isLoopback(url) else { throw ConnectionError.insecureAddress }
                if case .oauthClient(let clientID, _) = config.auth, clientID.trimmingCharacters(in: .whitespaces).isEmpty {
                    throw ConnectionError.missingClientID
                }
            }
        }
    }

    /// Whether a key given for `old` may go to `new`.
    static func isSameServer(_ old: ConnectionConfig, _ new: ConnectionConfig) -> Bool {
        switch (old.transport, new.transport) {
        case (.http(let old), .http(let new)):
            old.scheme?.lowercased() == new.scheme?.lowercased() && old.host?.lowercased() == new.host?.lowercased()
                && old.port == new.port
        case (.stdio, .stdio): true
        default: false
        }
    }

    private static func isHeaderName(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "!#$%&'*+-.^_`|~".contains($0)) }
    }

    /// This Mac, a `.local` name, or a private IPv4 address: home servers rarely have a certificate.
    static func isLocalNetwork(_ host: String) -> Bool {
        let host = host.lowercased()
        if ["localhost", "::1", "[::1]"].contains(host) || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, let first = parts[0], let second = parts[1], parts[2] != nil, parts[3] != nil else {
            return false
        }
        return switch (first, second) {
        case (127, _), (10, _), (192, 168), (169, 254): true
        case (172, 16...31): true
        default: false
        }
    }
}
