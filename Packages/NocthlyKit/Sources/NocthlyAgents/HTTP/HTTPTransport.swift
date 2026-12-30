import Foundation

public struct HTTPTransportRequest: Sendable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    /// Longest silence tolerated from the server, in seconds.
    public var idleTimeout: TimeInterval

    public init(
        method: String = "GET", url: URL, headers: [String: String] = [:], body: Data? = nil,
        idleTimeout: TimeInterval = 60
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.idleTimeout = idleTimeout
    }
}

/// Headers carry API keys, so a request never prints them.
extension HTTPTransportRequest: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "\(method) \(url.host ?? "")\(url.path)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["request": description]) }
}

public struct HTTPTransportResponse: Sendable {
    public var status: Int
    /// Names are lowercase.
    public var headers: [String: String]
    /// Chunks as they arrive, split anywhere. Ending the iteration early closes the connection.
    public var body: AsyncThrowingStream<Data, any Error>

    public init(status: Int, headers: [String: String] = [:], body: AsyncThrowingStream<Data, any Error>) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.lowercased(), $1) }, uniquingKeysWith: { first, _ in first })
        self.body = body
    }

    /// The whole body, or its first `limit` bytes.
    public func data(limit: Int = .max) async throws -> Data {
        var data = Data()
        for try await chunk in body {
            data.append(chunk)
            if data.count >= limit { return Data(data.prefix(limit)) }
        }
        try Task.checkCancellation()
        return data
    }
}

/// Sends a request and streams the answer. Returns as soon as the status and headers are known.
///
/// Throws `AgentError.network` when the connection fails and `CancellationError` when the task is cancelled.
/// An error status is a normal response.
public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPTransportRequest) async throws -> HTTPTransportResponse
}
