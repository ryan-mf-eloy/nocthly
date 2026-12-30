import Foundation
import MCP
import NocthlyCore

#if canImport(System)
import System
#else
@preconcurrency import SystemPackage
#endif

/// Offers Nocthly's own tools to another program over MCP, for the command-line bridge.
///
/// It decides nothing: `list` and `call` come from the app, and `call` is where approvals are asked.
public struct NocthlyMCPServer: Sendable {
    private let version: String
    private let instructions: String?
    private let list: @Sendable () async -> [ToolDescriptor]
    private let call: @Sendable (ToolCall) async throws -> ToolResult

    public init(
        version: String, instructions: String? = nil, list: @escaping @Sendable () async -> [ToolDescriptor],
        call: @escaping @Sendable (ToolCall) async throws -> ToolResult
    ) {
        self.version = version
        self.instructions = instructions
        self.list = list
        self.call = call
    }

    /// Serves one client. Returns when `input` ends or the task is cancelled. The descriptors stay open.
    public func serve(input: Int32, output: Int32) async throws {
        try await serve(StdioTransport(input: FileDescriptor(rawValue: input), output: FileDescriptor(rawValue: output)))
    }

    func serve(_ transport: any Transport) async throws {
        let server = Server(name: "nocthly", version: version, instructions: instructions, capabilities: [.tools])
        await server.setHandler(for: ListTools.self) { [list] _, _ in
            ListTools.Result(tools: await list().map(Tool.init))
        }
        await server.setHandler(for: CallTool.self) { [list, call] params, _ in
            guard await list().contains(where: { $0.name == params.name }) else {
                throw MCPError.invalidParams("Unknown tool: \(params.name)")
            }
            let request = ToolCall(
                id: UUID().uuidString, name: params.name,
                arguments: .object((params.arguments ?? [:]).mapValues(JSONValue.init))
            )
            do {
                return CallTool.Result(try await call(request))
            } catch let error as CancellationError {
                throw error
            } catch {
                return CallTool.Result(.text(error.localizedDescription, callID: request.id, isError: true))
            }
        }
        try await server.start(transport: transport)
        await withTaskCancellationHandler {
            try? await server.waitUntilFinished()
        } onCancel: {
            Task { await server.stop() }
        }
        await server.stop()
    }
}

extension Tool {
    init(_ tool: ToolDescriptor) {
        self.init(
            name: tool.name, description: tool.description, inputSchema: Value(tool.inputSchema), title: tool.title,
            annotations: Annotations(
                title: tool.title, readOnlyHint: tool.access == .read, destructiveHint: tool.access == .destructive
            )
        )
    }
}

extension CallTool.Result {
    init(_ result: ToolResult) {
        self.init(
            content: result.content.map { part in
                switch part {
                case .text(let text): .text(text)
                case .image(let image): .image(image.data, mimeType: image.mimeType)
                case .link(let url, let title): .resourceLink(Resource(name: title ?? url, uri: url))
                }
            },
            // MCP only allows an object here.
            structuredContent: result.structured.flatMap { $0.objectValue == nil ? nil : Value($0) },
            isError: result.isError
        )
    }
}
