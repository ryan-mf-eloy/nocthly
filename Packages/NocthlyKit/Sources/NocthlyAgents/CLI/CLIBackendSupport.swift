import Foundation
import NocthlyCore

/// How a command-line app starts Nocthly's tool server: the `nocthly-bridge` program and what it needs to reach
/// the running app.
public struct BridgeCommand: Hashable, Sendable {
    public var path: String
    public var arguments: [String]
    /// Holds the one-time token. It is handed to the app's tool configuration, never to a command line.
    public var environment: [String: String]

    public init(path: String, arguments: [String] = [], environment: [String: String] = [:]) {
        self.path = path
        self.arguments = arguments
        self.environment = environment
    }
}

extension BridgeCommand: CustomStringConvertible, CustomDebugStringConvertible {
    /// Leaves the environment out, so printing a command never shows its token.
    public var description: String { ([path] + arguments).joined(separator: " ") }
    public var debugDescription: String { description }
}

/// Gives the bridge command for one turn. Called once for every session a backend opens, in a task that inherits
/// the task-local values of whoever asked for the stream, so each turn can have its own one-time token.
public typealias BridgeCommandProvider = @Sendable (AgentRequest) async throws -> BridgeCommand

enum CLIBridge {
    /// The name the tool server is registered under in every app.
    static let serverName = "nocthly"

    static func command(for request: AgentRequest, from provider: BridgeCommandProvider?) async throws -> BridgeCommand? {
        guard let provider, !request.tools.isEmpty else { return nil }
        return try await provider(request)
    }
}

/// Runs a backend's turn as a stream that stops with its consumer.
func cliStream(
    _ body: @escaping @Sendable (_ emit: @escaping @Sendable (AgentEvent) -> Void) async throws -> Void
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

/// Runs `body`, and when the task is cancelled lets `cleanUp` finish in a task of its own before throwing.
func withCLICleanUp<Value>(
    _ body: () async throws -> Value, onCancel cleanUp: @escaping @Sendable () async -> Void
) async throws -> Value {
    do {
        let value = try await body()
        try Task.checkCancellation()
        return value
    } catch where error is CancellationError || Task.isCancelled {
        await Task { await cleanUp() }.value
        throw CancellationError()
    }
}

extension ProcessChannel {
    /// Reports the end of a turn, then gives the process a moment to save its session before the next one.
    func finish(_ reason: StopReason, _ emit: (AgentEvent) -> Void) async {
        stop(.finish)
        emit(.completed(reason))
        _ = await exit(within: .seconds(1))
    }

    /// The error for a process that went away before finishing its work.
    func unexpectedEnd(output: String = "") async -> AgentError {
        let errors = errorTail
        stop(.finish)
        let exit = await waitForExit()
        let message = [errors, errorTail, redact(output)].first { !$0.isEmpty }
        return .processFailed(
            exitCode: exit.status,
            message: message ?? L("O programa fechou sem responder.", "The program closed without answering.")
        )
    }
}

extension JSONValue {
    /// No value for `null`. Written out because `nil` is also a literal for `JSONValue.null`, so the usual
    /// `isNull ? nil : self` gives back the null.
    var unlessNull: JSONValue? { isNull ? Optional<JSONValue>.none : self }
}

/// Tool results as MCP writes them, which is how all three apps report them.
enum CLIToolContent {
    static func parse(_ value: JSONValue?) -> [ToolContent] {
        switch value {
        case .string(let text)?: text.isEmpty ? [] : [.text(text)]
        case .array(let blocks)?: blocks.compactMap(block)
        case .object?: value.flatMap(block).map { [$0] } ?? []
        default: []
        }
    }

    private static func block(_ block: JSONValue) -> ToolContent? {
        switch block["type"]?.stringValue {
        case "text": block["text"]?.stringValue.map(ToolContent.text)
        case "image":
            image(block["data"] ?? block["source"]?["data"], block["mimeType"] ?? block["source"]?["media_type"])
        case "resource_link":
            block["uri"]?.stringValue.map {
                .link(url: $0, title: (block["title"] ?? block["name"])?.stringValue)
            }
        case "resource":
            block["resource"]?["text"]?.stringValue.map(ToolContent.text)
                ?? block["resource"]?["uri"]?.stringValue.map { .link(url: $0, title: nil) }
        default: nil
        }
    }

    private static func image(_ data: JSONValue?, _ type: JSONValue?) -> ToolContent? {
        guard let text = data?.stringValue, let data = Data(base64Encoded: text) else { return nil }
        return .image(ImageAttachment(data: data, mimeType: type?.stringValue ?? "image/png"))
    }
}
