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

/// Carries the MCP transport's requests over a session that accepts the confirmed certificate. The transport
/// creates its own `URLSession` and has no hook for the certificate, but it does load through `protocolClasses`.
final class ConfirmedCertificateProtocol: URLProtocol {
    /// Marks a request with the fingerprint to accept. Never leaves this process.
    static let header = "X-Nocthly-Confirmed-Certificate"

    private var forwarder: Forwarder?

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, LocalCertificate.isEligible(url) else { return false }
        return request.value(forHTTPHeaderField: header) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var forwarded = request
        forwarded.setValue(nil, forHTTPHeaderField: Self.header)
        if forwarded.httpBody == nil, let stream = request.httpBodyStream {
            forwarded.httpBodyStream = nil
            forwarded.httpBody = Self.read(stream)
        }
        let confirmed = request.value(forHTTPHeaderField: Self.header) ?? ""
        let forwarder = Forwarder(source: self, confirmed: confirmed)
        self.forwarder = forwarder
        forwarder.start(forwarded)
    }

    override func stopLoading() {
        forwarder?.stop()
        forwarder = nil
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer[..<count])
        }
    }
}

/// `@unchecked Sendable`: `source` is only passed back to its own client, which takes calls from any thread, and
/// the rest is constant or behind a lock.
private final class Forwarder: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct State {
        var session: URLSession?
        var isStopped = false
    }

    private let source: URLProtocol
    private let confirmed: String
    private let state = MutexBox(State())

    init(source: URLProtocol, confirmed: String) {
        self.source = source
        self.confirmed = confirmed
    }

    func start(_ request: URLRequest) {
        let configuration = URLSessionConfiguration.ephemeral
        // The session that started the request has its own deadline, and an event stream may be silent for long.
        configuration.timeoutIntervalForRequest = 3600
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        state.withLock { $0.session = session }
        var request = request
        request.timeoutInterval = 3600
        session.dataTask(with: request).resume()
    }

    func stop() {
        let session = state.withLock { state in
            state.isStopped = true
            defer { state.session = nil }
            return state.session
        }
        // Also releases the session's strong reference to this object, and with it `source`.
        session?.invalidateAndCancel()
    }

    private var isActive: Bool { state.withLock { !$0.isStopped } }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let (disposition, credential) = LocalCertificate.answer(challenge, confirmed: confirmed)
        completionHandler(disposition, credential)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // The request carries the key: it goes nowhere else.
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        if isActive { source.client?.urlProtocol(source, didReceive: response, cacheStoragePolicy: .notAllowed) }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if isActive { source.client?.urlProtocol(source, didLoad: data) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        defer { session.finishTasksAndInvalidate() }
        guard isActive else { return }
        if let error {
            source.client?.urlProtocol(source, didFailWithError: error)
        } else {
            source.client?.urlProtocolDidFinishLoading(source)
        }
    }
}
#endif
