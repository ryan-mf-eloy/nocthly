import Foundation
import NocthlyCore

/// The rules for a certificate the system does not know: only at 127.0.0.1, and only the exact one the person
/// confirmed. The Obsidian plugin signs its own certificate, so there is no authority to ask.
public enum LocalCertificate {
    /// Whether a server at `url` may use a confirmed certificate.
    public static func isEligible(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host == "127.0.0.1"
    }

    /// Whether `url` stays on this Mac.
    static func isLoopback(_ url: URL) -> Bool {
        ["127.0.0.1", "localhost", "::1", "[::1]"].contains(url.host?.lowercased())
    }

    /// `a1b2…` → `A1:B2:…`, the way browsers and OpenSSL show it.
    public static func formatted(_ fingerprint: String) -> String {
        let digits = Array(normalized(fingerprint).uppercased())
        return stride(from: 0, to: digits.count, by: 2)
            .map { String(digits[$0..<min($0 + 2, digits.count)]) }
            .joined(separator: ":")
    }

    static func normalized(_ fingerprint: String) -> String {
        fingerprint.lowercased().filter(\.isHexDigit)
    }

    /// Two SHA-256 fingerprints, however they are written.
    static func matches(_ first: String, _ second: String) -> Bool {
        let (first, second) = (normalized(first), normalized(second))
        return first.count == 64 && first == second
    }
}

/// What the person is asked before a local certificate is accepted.
public struct LocalCertificateRequest: Hashable, Sendable {
    public var connectionName: String
    /// "127.0.0.1:27124"
    public var address: String
    /// SHA-256 of the certificate, as `A1:B2:…`.
    public var fingerprint: String
    /// The certificate is not the one confirmed before.
    public var isChange: Bool

    public init(connectionName: String, address: String, fingerprint: String, isChange: Bool) {
        self.connectionName = connectionName
        self.address = address
        self.fingerprint = fingerprint
        self.isChange = isChange
    }
}
