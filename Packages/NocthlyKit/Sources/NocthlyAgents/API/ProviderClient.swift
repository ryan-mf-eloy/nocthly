import Foundation
import NocthlyCore

/// A provider's error answer, ready to be mapped to `AgentError`.
struct ProviderFailure: Hashable, Sendable {
    var status: Int
    var headers: [String: String] = [:]
    var body: JSONValue?

    /// Every provider nests its error under "error".
    var error: JSONValue? { body?["error"] }

    var message: String {
        error?["message"]?.stringValue ?? L("O servidor respondeu com o erro \(status).", "The server answered with error \(status).")
    }

    var retryAfter: TimeInterval? {
        if let milliseconds = headers["retry-after-ms"].flatMap(Double.init), milliseconds >= 0 { return milliseconds / 1000 }
        return headers["retry-after"].flatMap(Double.init).flatMap { $0 >= 0 ? $0 : nil }
    }
}

extension AgentError {
    static var unreadable: AgentError {
        .invalidResponse(L("O servidor enviou uma resposta que o Nocthly não entendeu.", "The server sent an answer Nocthly could not read."))
    }

    static var interrupted: AgentError {
        .network(L("a conexão caiu antes do fim da resposta.", "the connection dropped before the answer ended."))
    }

    /// Worth trying again: nothing is wrong with the request itself.
    var isTransient: Bool {
        switch self {
        case .rateLimited, .overloaded, .network: true
        case .missingKey, .unauthorized, .invalidResponse, .processFailed, .unavailable: false
        }
    }
}

/// Turns one provider's server-sent events into `AgentEvent`s.
protocol ProviderStreamDecoder: Sendable {
    /// True once the provider said how the answer ended.
    var isFinished: Bool { get }
    mutating func consume(_ event: ServerSentEvent) throws -> [AgentEvent]
}

/// What the three API backends share: the key, the request and the reading of the stream.
struct ProviderClient: Sendable {
    let backend: BackendID
    let secrets: any SecretStore
    let transport: any HTTPTransport

    func key() throws -> String {
        let stored = try secrets.secret(for: backend.rawValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let stored, !stored.isEmpty else { throw AgentError.missingKey(backend) }
        return stored
    }

    func availability() -> BackendAvailability {
        do {
            _ = try key()
            return .ready(detail: nil)
        } catch is AgentError {
            return .needsKey
        } catch let error as SecretsClosed {
            return .unavailable(reason: error.localizedDescription)
        } catch {
            return .unavailable(reason: L("Não foi possível ler as Chaves do macOS.", "Could not read the macOS Keychain."))
        }
    }

    func json(_ request: HTTPTransportRequest, mapping: (ProviderFailure) -> AgentError) async throws -> JSONValue {
        let response = try await transport.send(request)
        guard (200..<300).contains(response.status) else { throw try await failure(response, mapping: mapping) }
        do {
            return try JSONValue(parsing: try await response.data())
        } catch is DecodingError {
            throw AgentError.unreadable
        }
    }

    func stream(
        _ request: HTTPTransportRequest, decoder: some ProviderStreamDecoder,
        mapping: (ProviderFailure) -> AgentError, emit: (AgentEvent) -> Void
    ) async throws {
        let response = try await transport.send(request)
        guard (200..<300).contains(response.status) else { throw try await failure(response, mapping: mapping) }
        var decoder = decoder
        var parser = SSEParser()
        do {
            for try await chunk in response.body {
                for event in parser.feed(chunk) {
                    try decoder.consume(event).forEach(emit)
                    if decoder.isFinished { return }
                }
            }
            try Task.checkCancellation()
            if let event = parser.finish() { try decoder.consume(event).forEach(emit) }
        } catch let error as AgentError {
            throw redacted(error)
        }
        if !decoder.isFinished {
            throw AgentError.interrupted
        }
    }

    private func failure(_ response: HTTPTransportResponse, mapping: (ProviderFailure) -> AgentError) async throws -> AgentError {
        let data = try await response.data(limit: 64 * 1024)
        return redacted(mapping(ProviderFailure(status: response.status, headers: response.headers, body: try? JSONValue(parsing: data))))
    }

    /// Providers may quote the request back in an error message; the key must not travel with it.
    private func redacted(_ error: AgentError) -> AgentError {
        guard let key = try? key() else { return error }
        func clean(_ text: String) -> String { text.replacingOccurrences(of: key, with: "•••") }
        return switch error {
        case .network(let text): .network(clean(text))
        case .invalidResponse(let text): .invalidResponse(clean(text))
        case .unavailable(let text): .unavailable(clean(text))
        case .processFailed(let code, let text): .processFailed(exitCode: code, message: clean(text))
        case .missingKey, .unauthorized, .rateLimited, .overloaded: error
        }
    }
}

extension AsyncThrowingStream where Element == AgentEvent, Failure == any Error {
    /// Runs `body` in a task that ends with the stream's consumer.
    static func agentEvents(
        _ body: @escaping @Sendable (_ emit: (AgentEvent) -> Void) async throws -> Void
    ) -> AsyncThrowingStream<AgentEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await body { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Built from pieces that are known to be valid, so failure is a programming error in this module.
func providerURL(_ base: URL, _ path: String, query: [String: String] = [:]) -> URL {
    let url = base.appending(path: path)
    guard !query.isEmpty else { return url }
    return url.appending(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
}

/// Whether a model id is one of `names` or a dated snapshot of it.
func modelID(_ id: String, isAnyOf names: [String]) -> Bool {
    names.contains { id == $0 || id.hasPrefix($0 + "-20") }
}
