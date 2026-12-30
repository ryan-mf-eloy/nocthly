import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NocthlyCore

/// Streams through a delegate because `URLSession.bytes` does not exist on Linux, where the tests run.
public final class URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession
    private let exchanges: Exchanges

    /// - Parameter configuration: the default keeps no cache, cookies or credentials on disk.
    public init(configuration: URLSessionConfiguration = .ephemeral) {
        exchanges = Exchanges()
        session = URLSession(configuration: configuration, delegate: exchanges, delegateQueue: nil)
    }

    deinit { session.finishTasksAndInvalidate() }

    public func send(_ request: HTTPTransportRequest) async throws -> HTTPTransportResponse {
        try Task.checkCancellation()
        var urlRequest = URLRequest(url: request.url, timeoutInterval: request.idleTimeout)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }

        let task = session.dataTask(with: urlRequest)
        let (body, chunks) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        chunks.onTermination = { _ in task.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { head in
                exchanges.begin(task.taskIdentifier, Exchanges.Exchange(head: head, body: body, chunks: chunks))
                task.resume()
                // Cancellation may have fired before the exchange was registered.
                if Task.isCancelled { exchanges.abort(task.taskIdentifier) }
            }
        } onCancel: {
            task.cancel()
            exchanges.abort(task.taskIdentifier)
        }
    }
}

private final class Exchanges: NSObject, URLSessionDataDelegate {
    struct Exchange: Sendable {
        /// Answered once: by the response, or by a failure before it.
        var head: CheckedContinuation<HTTPTransportResponse, any Error>?
        var body: AsyncThrowingStream<Data, any Error>
        var chunks: AsyncThrowingStream<Data, any Error>.Continuation
    }

    private let running = MutexBox<[Int: Exchange]>([:])

    func begin(_ id: Int, _ exchange: Exchange) { running.withLock { $0[id] = exchange } }

    /// Gives up before the headers arrived. Once they did, the body stream carries the cancellation.
    func abort(_ id: Int) {
        let aborted = running.withLock { all -> Exchange? in
            all[id]?.head == nil ? nil : all.removeValue(forKey: id)
        }
        aborted?.head?.resume(throwing: CancellationError())
        aborted?.chunks.finish(throwing: CancellationError())
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        // Anything but HTTP ends the task, which then fails the exchange.
        guard let http = response as? HTTPURLResponse, let exchange = running.withLock({ all -> Exchange? in
            let current = all[dataTask.taskIdentifier]
            all[dataTask.taskIdentifier]?.head = nil
            return current
        }) else {
            completionHandler(.cancel)
            return
        }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields { headers["\(name)"] = "\(value)" }
        exchange.head?.resume(returning: HTTPTransportResponse(status: http.statusCode, headers: headers, body: exchange.body))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        _ = running.withLock { $0[dataTask.taskIdentifier] }?.chunks.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let exchange = running.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        let failure = error.map(Self.failure)
        exchange.head?.resume(throwing: failure ?? AgentError.network(L("resposta vazia do servidor.", "empty response from the server.")))
        exchange.chunks.finish(throwing: failure)
    }

    /// Redirects are refused: following one would resend the API key to another address.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    private static func failure(_ error: any Error) -> any Error {
        if (error as? URLError)?.code == .cancelled { return CancellationError() }
        return AgentError.network(error.localizedDescription)
    }
}
