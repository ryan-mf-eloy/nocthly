#if canImport(Security)
import CryptoKit
import Foundation
import NocthlyCore
import Security

extension LocalCertificate {
    /// SHA-256 of the server's own certificate.
    static func fingerprint(of trust: SecTrust) -> String? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            return nil
        }
        let data = SecCertificateCopyData(leaf) as Data
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The fingerprint of the server at `url`. Sends nothing: the handshake is dropped once the certificate arrives.
    static func readFingerprint(at url: URL) async throws -> String {
        guard isEligible(url) else { throw ConnectionError.certificateUnavailable }
        let probe = CertificateProbe()
        let session = URLSession(configuration: .ephemeral, delegate: probe, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "HEAD"
        do {
            _ = try await session.data(for: request)
        } catch {
            if let found = probe.fingerprint { return found }
            throw error
        }
        throw ConnectionError.certificateUnavailable
    }

    static func answer(
        _ challenge: URLAuthenticationChallenge, confirmed: String
    ) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            return (.performDefaultHandling, nil)
        }
        guard space.host == "127.0.0.1", let trust = space.serverTrust, let found = fingerprint(of: trust),
            matches(found, confirmed)
        else { return (.cancelAuthenticationChallenge, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }
}

/// A delegate for a `URLSession` that talks to a local server whose certificate the person confirmed.
public final class LocalCertificateDelegate: NSObject, URLSessionDelegate {
    private let confirmed: String

    public init(confirmedFingerprint: String) {
        confirmed = confirmedFingerprint
    }

    public func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let (disposition, credential) = LocalCertificate.answer(challenge, confirmed: confirmed)
        completionHandler(disposition, credential)
    }
}

private final class CertificateProbe: NSObject, URLSessionDelegate {
    private let found = MutexBox<String?>(nil)
    var fingerprint: String? { found.withLock { $0 } }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if let trust = challenge.protectionSpace.serverTrust {
            let fingerprint = LocalCertificate.fingerprint(of: trust)
            found.withLock { $0 = fingerprint }
        }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}
#endif
