import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct ServerTests {
    private let search = ToolDescriptor(
        name: "notes_search", title: "Search notes", description: "Finds notes",
        inputSchema: ["type": "object", "properties": ["query": ["type": "string"]]], access: .read
    )

    private func server(_ seen: MutexBox<[ToolCall]>) -> NocthlyMCPServer {
        let erase = ToolDescriptor(
            name: "notes_delete", title: "Delete", description: "", inputSchema: ["type": "object"], access: .destructive
        )
        return NocthlyMCPServer(version: "1.2", instructions: "Notes of this Mac.", list: { [search] in [search, erase] }) { call in
            seen.withLock { $0.append(call) }
            if call.name == "notes_delete" { throw ConnectionError.toolBlocked("notes_delete") }
            return ToolResult(callID: call.id, content: [.text("one"), .link(url: "https://a.test", title: "A")], structured: ["n": 1])
        }
    }

    @Test func servesTheInjectedTools() async throws {
        let seen = MutexBox<[ToolCall]>([])
        let (transport, other) = InMemoryTransport.makePair()
        let serving = Task { [server = server(seen)] in try await server.serve(other) }
        let client = Client(name: "test", version: "1")
        let info = try await client.connect(transport: transport)
        #expect(info.serverInfo?.name == "nocthly" && info.instructions == "Notes of this Mac.")
        let tools = try await client.listTools().tools
        #expect(tools.map(\.name) == ["notes_search", "notes_delete"])
        #expect(tools[0].annotations.readOnlyHint == true && tools[1].annotations.destructiveHint == true)
        #expect(tools[0].title == "Search notes")

        let result = try await client.callTool(name: "notes_search", arguments: ["query": "x"])
        #expect(result.structuredContent == ["n": 1] && result.content.count == 2 && !result.isError)
        #expect(seen.withLock { $0[0].arguments } == ["query": "x"])
        let refused = try await client.callTool(name: "notes_delete", arguments: [:])
        #expect(refused.isError)
        await #expect(throws: (any Error).self) { try await client.callTool(name: "other", arguments: [:]) }
        #expect(seen.withLock { $0.count } == 2)
        await client.disconnect()
        try await serving.value
    }

    @Test func endsWithItsInput() async throws {
        let (input, output) = (Pipe(), Pipe())
        let server = server(MutexBox([]))
        let (read, write) = (input.fileHandleForReading.fileDescriptor, output.fileHandleForWriting.fileDescriptor)
        let serving = Task { try await server.serve(input: read, output: write) }
        let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#
        try input.fileHandleForWriting.write(contentsOf: Data((hello + "\n").utf8))
        let handle = output.fileHandleForReading
        let answer = await Task.detached { handle.availableData }.value
        #expect(try JSONValue(parsing: answer)["result"]?["serverInfo"]?["name"] == "nocthly")
        try input.fileHandleForWriting.close()
        try await serving.value
        withExtendedLifetime((input, output)) {}
    }

    @Test func stopsWhenCancelled() async throws {
        let (transport, other) = InMemoryTransport.makePair()
        let serving = Task { [server = server(MutexBox([]))] in try await server.serve(other) }
        let client = Client(name: "test", version: "1")
        _ = try await client.connect(transport: transport)
        serving.cancel()
        try? await serving.value
        await client.disconnect()
    }
}
