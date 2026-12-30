import Foundation
import NocthlyCore

struct CLIRPCError: Error, Hashable, Sendable {
    var code: Int
    var message: String

    static let methodNotFound = -32601
}

enum CLIRPCMessage: Hashable, Sendable {
    case notification(method: String, params: JSONValue)
    case request(id: JSONValue, method: String, params: JSONValue)
    case result(id: JSONValue, JSONValue)
    case failure(id: JSONValue, CLIRPCError)

    init?(_ line: String) {
        guard let value = try? JSONValue(parsing: line), value.objectValue != nil else { return nil }
        let id = value["id"]?.unlessNull
        let params = value["params"] ?? [:]
        if let method = value["method"]?.stringValue {
            self = id.map { .request(id: $0, method: method, params: params) } ?? .notification(method: method, params: params)
        } else if let id, let error = value["error"], !error.isNull {
            self = .failure(id: id, CLIRPCError(
                code: error["code"]?.intValue ?? 0, message: error["message"]?.stringValue ?? error.jsonString
            ))
        } else if let id {
            self = .result(id: id, value["result"] ?? .null)
        } else {
            return nil
        }
    }
}

/// JSON-RPC over a process's standard streams, one message per line.
///
/// The conversation is sequential: `call` sends a request and reads until its answer arrives, handing everything
/// else to a closure in order. Reading at the pace of the consumer is what gives back-pressure. Used by one task.
final class CLIRPCPeer {
    let channel: ProcessChannel
    /// Codex leaves the version out; the Agent Client Protocol requires it.
    private let writesVersion: Bool
    private var lastID = 0
    /// Output that was not a message, such as a crash report. Shown if the process then ends.
    private var strayOutput: [String] = []

    init(_ channel: ProcessChannel, writesVersion: Bool) {
        self.channel = channel
        self.writesVersion = writesVersion
    }

    /// The next message, skipping lines that are not one. Throws `processFailed` when the process ends.
    func next(until deadline: ContinuousClock.Instant? = nil) async throws -> CLIRPCMessage {
        while true {
            let line: String?
            if let deadline {
                let channel = channel
                line = try await withCLITimeout(ContinuousClock.now.duration(to: deadline)) {
                    try await channel.nextLine()
                }
            } else {
                line = try await channel.nextLine()
            }
            guard let line else {
                try Task.checkCancellation()
                throw await channel.unexpectedEnd(output: strayOutput.joined(separator: "\n"))
            }
            if let message = CLIRPCMessage(line) { return message }
            strayOutput = strayOutput.suffix(9) + [String(line.prefix(400))]
        }
    }

    /// Sends a request and returns its result. `onMessage` gets the notifications and requests that come before it.
    func call(
        _ method: String, _ params: JSONValue, timeout: Duration? = nil,
        onMessage: (CLIRPCMessage) async throws -> Void
    ) async throws -> JSONValue {
        lastID += 1
        let id = JSONValue.int(lastID)
        try await write(["id": id, "method": .string(method), "params": params])
        let deadline = timeout.map { ContinuousClock.now + $0 }
        while true {
            let message: CLIRPCMessage
            do { message = try await next(until: deadline) } catch is CLITimeout {
                throw AgentError.unavailable(L(
                    "O programa demorou demais para responder.", "The program took too long to answer."
                ))
            }
            switch message {
            case .result(id, let result): return result
            case .failure(id, let error): throw error
            case .result, .failure: continue
            case .request, .notification: try await onMessage(message)
            }
        }
    }

    /// The same, for steps where nothing else is expected: requests from the other side are turned down.
    func call(_ method: String, _ params: JSONValue, timeout: Duration? = nil) async throws -> JSONValue {
        try await call(method, params, timeout: timeout) { [self] message in
            if case .request(let id, let method, _) = message { try await refuse(id, method) }
        }
    }

    func notify(_ method: String, _ params: JSONValue = [:]) async throws {
        try await write(["method": .string(method), "params": params])
    }

    func respond(_ id: JSONValue, _ result: JSONValue) async throws {
        try await write(["id": id, "result": result])
    }

    func refuse(_ id: JSONValue, _ method: String) async throws {
        try await write(["id": id, "error": [
            "code": .int(CLIRPCError.methodNotFound), "message": .string("Method not supported: \(method)"),
        ]])
    }

    private func write(_ message: [String: JSONValue]) async throws {
        do {
            try await channel.send(Self.line(message, writesVersion: writesVersion))
        } catch is ProcessChannelError {
            // The reason is in what the process left behind.
            while let line = try await channel.nextLine() {
                if CLIRPCMessage(line) == nil { strayOutput = strayOutput.suffix(9) + [String(line.prefix(400))] }
            }
            throw await channel.unexpectedEnd(output: strayOutput.joined(separator: "\n"))
        }
    }

    static func line(_ message: [String: JSONValue], writesVersion: Bool) -> String {
        var message = message
        if writesVersion { message["jsonrpc"] = "2.0" }
        return JSONValue.object(message).jsonString
    }
}
