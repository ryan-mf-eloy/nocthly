import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NocthlyCore

/// What arrives of an answer, in order.
enum LinkArrival: Sendable {
    /// The names of the headers are in lowercase.
    case head(status: Int, headers: [String: String])
    case body(Data)
}

/// Sends the requests of one preview, and is thrown away with it.
protocol LinkWire: Sendable {
    /// One request, without going where the answer sends.
    /// - Parameter receive: answers `false` when it had enough, which ends the request there.
    func send(_ request: URLRequest, receive: @escaping @Sendable (LinkArrival) -> Bool) async throws
    func close()
}

/// The real one. It has no memory: no cookies, cache or passwords, not even of the request before.
final class LinkSession: LinkWire {
    private let session: URLSession
    private let listener = Listener()

    init(configuration: URLSessionConfiguration = LinkSession.configuration) {
        session = URLSession(configuration: configuration, delegate: listener, delegateQueue: nil)
    }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = LinkFetcher.Limit.seconds
        #if canImport(Darwin)
        // Low Data Mode is a way to say that this can wait.
        configuration.allowsConstrainedNetworkAccess = false
        #endif
        return configuration
    }

    func send(_ request: URLRequest, receive: @escaping @Sendable (LinkArrival) -> Bool) async throws {
        try Task.checkCancellation()
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                listener.begin(task.taskIdentifier, .init(receive: receive, end: continuation))
                task.resume()
                // It may have been told to stop before anybody was listening.
                if Task.isCancelled { listener.abort(task.taskIdentifier) }
            }
        } onCancel: {
            task.cancel()
            listener.abort(task.taskIdentifier)
        }
    }

    func close() { session.invalidateAndCancel() }
}

private final class Listener: NSObject, URLSessionDataDelegate {
    struct Exchange: Sendable {
        var receive: @Sendable (LinkArrival) -> Bool
        var end: CheckedContinuation<Void, any Error>
        var hadEnough = false
    }

    private let running = MutexBox<[Int: Exchange]>([:])

    func begin(_ id: Int, _ exchange: Exchange) { running.withLock { $0[id] = exchange } }

    func abort(_ id: Int) { running.withLock { $0.removeValue(forKey: id) }?.end.resume(throwing: CancellationError()) }

    /// Whether the request goes on.
    private func pass(_ arrival: LinkArrival, to id: Int) -> Bool {
        guard let exchange = running.withLock({ $0[id] }), !exchange.hadEnough else { return false }
        if exchange.receive(arrival) { return true }
        running.withLock { $0[id]?.hadEnough = true }
        return false
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else { return completionHandler(.cancel) }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields { headers["\(name)".lowercased()] = "\(value)" }
        completionHandler(pass(.head(status: http.statusCode, headers: headers), to: dataTask.taskIdentifier) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !pass(.body(data), to: dataTask.taskIdentifier) { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let exchange = running.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error, !exchange.hadEnough {
            exchange.end.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : error)
        } else {
            exchange.end.resume()
        }
    }

    /// Where a site sends is looked at before anybody goes there.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    /// Nobody signs in here: not with a password, a certificate, or the account of the company on this Mac.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        #if canImport(Darwin)
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust { return completionHandler(.performDefaultHandling, nil) }
        #endif
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}
