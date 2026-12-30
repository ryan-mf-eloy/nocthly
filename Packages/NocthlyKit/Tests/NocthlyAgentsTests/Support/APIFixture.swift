import Foundation
import Testing
@testable import NocthlyAgents
import NocthlyCore

enum APIFixture {
    static func data(_ path: String) throws -> Data {
        let folder = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try Data(contentsOf: folder.appending(path: path))
    }

    static func json(_ path: String) throws -> JSONValue { try JSONValue(parsing: data(path)) }
}

/// Answers requests in order with prepared responses and records what was sent.
final class ScriptedTransport: HTTPTransport {
    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var chunks: [Data] = []
        var failure: AgentError?

        /// - Parameter chunkSize: small sizes split events, lines and characters.
        static func stream(_ data: Data, chunkSize: Int = 37) -> Reply {
            Reply(headers: ["Content-Type": "text/event-stream"], chunks: stride(from: 0, to: data.count, by: chunkSize).map {
                Data(data.dropFirst($0).prefix(chunkSize))
            })
        }

        static func json(_ value: JSONValue, status: Int = 200, headers: [String: String] = [:]) -> Reply {
            Reply(status: status, headers: headers, chunks: [Data(value.jsonString.utf8)])
        }
    }

    private let replies: MutexBox<[Reply]>
    private let sent = MutexBox<[HTTPTransportRequest]>([])

    init(_ replies: Reply...) { self.replies = MutexBox(replies) }

    var requests: [HTTPTransportRequest] { sent.withLock { $0 } }
    func body(_ index: Int = 0) throws -> JSONValue { try JSONValue(parsing: #require(requests[index].body)) }

    func send(_ request: HTTPTransportRequest) async throws -> HTTPTransportResponse {
        sent.withLock { $0.append(request) }
        guard let reply = replies.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { throw AgentError.network("No reply left") }
        if let failure = reply.failure, reply.chunks.isEmpty { throw failure }
        return HTTPTransportResponse(status: reply.status, headers: reply.headers, body: AsyncThrowingStream { continuation in
            reply.chunks.forEach { continuation.yield($0) }
            continuation.finish(throwing: reply.failure)
        })
    }
}

struct CollectedEvents {
    var events: [AgentEvent] = []
    var error: AgentError?

    var text: String { events.compactMap { if case .textDelta(let text) = $0 { text } else { nil } }.joined() }
    var calls: [ToolCall] { events.compactMap { if case .toolCall(let call) = $0 { call } else { nil } } }
    var stop: StopReason? { events.compactMap { if case .completed(let reason) = $0 { reason } else { nil } }.first }
    var usage: TokenUsage? { events.compactMap { if case .usage(let usage) = $0 { usage } else { nil } }.last }
    /// The message an answer would be saved as.
    func message(from backend: BackendID) -> ChatMessage {
        var draft = AnswerDraft(model: ModelRef(backend: backend, model: ""), date: Date())
        events.forEach { draft.apply($0) }
        return draft.message
    }
}

func collectEvents(_ stream: AsyncThrowingStream<AgentEvent, any Error>) async throws -> CollectedEvents {
    var collected = CollectedEvents()
    do {
        for try await event in stream { collected.events.append(event) }
    } catch let error as AgentError {
        collected.error = error
    }
    return collected
}

let testSecrets = InMemorySecretStore(["anthropicAPI": "sk-ant-secret", "openAIAPI": "sk-oai-secret", "geminiAPI": "AIza-secret"])

func testTool(_ name: String, _ access: ToolAccess = .read, origin: ToolOrigin = .native, schema: JSONValue = ["type": "object"]) -> ToolDescriptor {
    ToolDescriptor(name: name, title: name, description: "Does \(name)", inputSchema: schema, access: access, origin: origin)
}
