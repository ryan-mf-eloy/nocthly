#if canImport(Security)
import Foundation
import MCP
import NocthlyCore

/// Carries the MCP transport's requests over a session with rules of our own: about certificates, about redirects, and
/// about what a server says when it refuses (see `RefusalReader`). The transport creates its own `URLSession` and has no
/// hook for any of them, but it does load through `protocolClasses`.
final class GuardedRequestProtocol: URLProtocol {
    /// Marks a request with the fingerprint to accept. No mark leaves this process.
    static let certificateMark = "X-Nocthly-Confirmed-Certificate"
    /// Marks a request with a key that a redirect must not take to another server.
    static let keyMark = "X-Nocthly-Keeps-Key"
    /// Marks every request of the transport.
    static let mark = "X-Nocthly-Guarded"
    static let marks = [certificateMark, keyMark, mark]

    private var forwarder: Forwarder?

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, ["http", "https"].contains(url.scheme?.lowercased()) else { return false }
        if request.value(forHTTPHeaderField: certificateMark) != nil { return LocalCertificate.isEligible(url) }
        return request.value(forHTTPHeaderField: keyMark) != nil || request.value(forHTTPHeaderField: mark) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var forwarded = request
        for mark in Self.marks { forwarded.setValue(nil, forHTTPHeaderField: mark) }
        if forwarded.httpBody == nil, let stream = request.httpBodyStream {
            forwarded.httpBodyStream = nil
            forwarded.httpBody = Self.read(stream)
        }
        let forwarder = Forwarder(
            source: self, request: forwarded, confirmed: request.value(forHTTPHeaderField: Self.certificateMark),
            keepsKey: request.value(forHTTPHeaderField: Self.keyMark) != nil
        )
        self.forwarder = forwarder
        forwarder.start()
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

/// A session, and whose each of its tasks is.
private final class Relay: NSObject, URLSessionDataDelegate, Sendable {
    /// For every server whose certificate the system judges, so that connections stay open from one request to the next.
    /// It keeps nothing: accounts of the same service share it.
    static let shared = Relay()

    private let session = MutexBox<URLSession?>(nil)
    private let forwarders = MutexBox<[Int: Forwarder]>([:])

    func start(_ request: URLRequest, for forwarder: Forwarder) -> URLSessionTask {
        let session = session.withLock { known in
            if let known { return known }
            let made = URLSession(configuration: Self.configuration, delegate: self, delegateQueue: Self.queue)
            known = made
            return made
        }
        let task = session.dataTask(with: request)
        forwarders.withLock { $0[task.taskIdentifier] = forwarder }
        task.resume()
        return task
    }

    /// Also releases the strong reference of the session to this object.
    func close() { session.withLock { $0.take() }?.invalidateAndCancel() }

    private static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        // The session that started the request has its own deadline, and an event stream may be silent for long.
        configuration.timeoutIntervalForRequest = 3600
        configuration.httpMaximumConnectionsPerHost = HTTPClientTransport.defaultMaximumConnectionsPerHost * 4
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return configuration
    }

    private static var queue: OperationQueue {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }

    private func forwarder(of task: URLSessionTask) -> Forwarder? { forwarders.withLock { $0[task.taskIdentifier] } }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let confirmed = forwarder(of: task)?.confirmed else { return completionHandler(.performDefaultHandling, nil) }
        let (disposition, credential) = LocalCertificate.answer(challenge, confirmed: confirmed)
        completionHandler(disposition, credential)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(forwarder(of: task)?.next(request, after: response))
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        forwarder(of: dataTask)?.receive(response)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { forwarder(of: dataTask)?.receive(data) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        forwarders.withLock { $0.removeValue(forKey: task.taskIdentifier) }?.finish(error)
    }
}

/// `@unchecked Sendable`: `source` is only passed back to its own client, which takes calls from any thread, and
/// the rest is constant or behind a lock.
private final class Forwarder: @unchecked Sendable {
    private struct State {
        var task: URLSessionTask?
        var isStopped = false
        /// A refusal whose reason is still coming.
        var refusal: (response: HTTPURLResponse, body: Data)?
    }

    private let source: URLProtocol
    private let request: URLRequest
    /// The certificate to accept; `nil` leaves it to the system.
    let confirmed: String?
    private let keepsKey: Bool
    private let relay: Relay
    private let state = MutexBox(State())

    init(source: URLProtocol, request: URLRequest, confirmed: String?, keepsKey: Bool) {
        self.source = source
        self.request = request
        self.confirmed = confirmed
        self.keepsKey = keepsKey
        // A connection opened with a certificate of one's own is not for anybody else.
        relay = confirmed == nil ? .shared : Relay()
    }

    func start() {
        var request = request
        request.timeoutInterval = 3600
        let task = relay.start(request, for: self)
        let isStopped = state.withLock { state in
            state.task = task
            return state.isStopped
        }
        if isStopped { task.cancel() }
    }

    func stop() {
        let task = state.withLock { state in
            state.isStopped = true
            return state.task.take()
        }
        task?.cancel()
        if confirmed != nil { relay.close() }
    }

    private var isActive: Bool { state.withLock { !$0.isStopped } }

    /// `nil` when the redirect is not followed from here.
    func next(_ request: URLRequest, after response: HTTPURLResponse) -> URLRequest? {
        guard confirmed == nil, isActive else { return nil }
        guard !keepsKey else {
            // The request carries the key: it goes nowhere else.
            guard let origin = self.request.url, let target = request.url, ConnectionRules.isSameOrigin(origin, target) else { return nil }
            return request
        }
        // The transport has rules of its own about what goes along, so it is the one to follow.
        var request = request
        request.setValue("1", forHTTPHeaderField: GuardedRequestProtocol.mark)
        source.client?.urlProtocol(source, wasRedirectedTo: request, redirectResponse: response)
        let task = state.withLock { state in
            state.isStopped = true
            return state.task.take()
        }
        task?.cancel()
        source.client?.urlProtocol(source, didFailWithError: CocoaError(.userCancelled))
        return nil
    }

    func receive(_ response: URLResponse) {
        guard isActive else { return }
        if let response = response as? HTTPURLResponse, RefusalReader.reads(request.httpMethod, status: response.statusCode) {
            state.withLock { $0.refusal = (response, Data()) }
        } else {
            source.client?.urlProtocol(source, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
    }

    func receive(_ data: Data) {
        guard isActive else { return }
        let isKept = state.withLock { state in
            guard state.refusal != nil else { return false }
            state.refusal?.body.append(data)
            return true
        }
        guard isKept else { source.client?.urlProtocol(source, didLoad: data); return }
        // Nobody writes a reason this long.
        if state.withLock({ ($0.refusal?.body.count ?? 0) > RefusalReader.limit }) { deliverRefusal(isWhole: false) }
    }

    func finish(_ error: (any Error)?) {
        defer { if confirmed != nil { relay.close() } }
        guard isActive else { return }
        deliverRefusal(isWhole: error == nil)
        if let error {
            source.client?.urlProtocol(source, didFailWithError: error)
        } else {
            source.client?.urlProtocolDidFinishLoading(source)
        }
    }

    private func deliverRefusal(isWhole: Bool) {
        guard let (response, body) = state.withLock({ $0.refusal.take() }) else { return }
        var reply = response, content = body
        if isWhole, let url = response.url, let meant = RefusalReader.meant(
            by: body, to: request.httpBody ?? Data(), status: response.statusCode, challenge: response.value(forHTTPHeaderField: "WWW-Authenticate"),
            hasSession: request.value(forHTTPHeaderField: "Mcp-Session-Id") != nil
        ), let made = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "Content-Length": "\(meant.count)"]
        ) {
            (reply, content) = (made, meant)
        }
        source.client?.urlProtocol(source, didReceive: reply, cacheStoragePolicy: .notAllowed)
        if !content.isEmpty { source.client?.urlProtocol(source, didLoad: content) }
    }
}
#endif
