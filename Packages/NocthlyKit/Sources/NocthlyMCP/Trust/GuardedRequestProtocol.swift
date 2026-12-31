#if canImport(Security)
import Foundation
import NocthlyCore

/// Carries the MCP transport's requests over a session with rules of our own about certificates and redirects. The
/// transport creates its own `URLSession` and has no hook for either, but it does load through `protocolClasses`.
final class GuardedRequestProtocol: URLProtocol {
    /// Marks a request with the fingerprint to accept. No mark leaves this process.
    static let certificateMark = "X-Nocthly-Confirmed-Certificate"
    /// Marks a request with a key that a redirect must not take to another server.
    static let keyMark = "X-Nocthly-Keeps-Key"

    private var forwarder: Forwarder?

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        if request.value(forHTTPHeaderField: certificateMark) != nil { return LocalCertificate.isEligible(url) }
        return request.value(forHTTPHeaderField: keyMark) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var forwarded = request
        forwarded.setValue(nil, forHTTPHeaderField: Self.certificateMark)
        forwarded.setValue(nil, forHTTPHeaderField: Self.keyMark)
        if forwarded.httpBody == nil, let stream = request.httpBodyStream {
            forwarded.httpBodyStream = nil
            forwarded.httpBody = Self.read(stream)
        }
        let forwarder = Forwarder(source: self, confirmed: request.value(forHTTPHeaderField: Self.certificateMark))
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
    /// The certificate to accept; `nil` leaves it to the system.
    private let confirmed: String?
    private let state = MutexBox(State())

    init(source: URLProtocol, confirmed: String?) {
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
        guard let confirmed else { return completionHandler(.performDefaultHandling, nil) }
        let (disposition, credential) = LocalCertificate.answer(challenge, confirmed: confirmed)
        completionHandler(disposition, credential)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // The request carries the key: it goes nowhere else.
        guard confirmed == nil, let origin = task.originalRequest?.url, let target = request.url,
            ConnectionRules.isSameOrigin(origin, target)
        else { return completionHandler(nil) }
        completionHandler(request)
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
