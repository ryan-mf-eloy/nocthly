import Foundation
import MCP
import NocthlyCore
import Testing
@testable import NocthlyMCP

#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// An MCP server on this machine, to see the requests go through the session of the app and not a stand-in for it.
private final class LoopbackMCP: Sendable {
    let port: UInt16
    let paths = MutexBox<[String]>([])
    private let isOver = MutexBox(false)

    init() throws {
        #if canImport(Glibc)
        let kind = Int32(SOCK_STREAM.rawValue)
        #else
        let kind = SOCK_STREAM
        #endif
        signal(SIGPIPE, SIG_IGN)
        let descriptor = socket(AF_INET, kind, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = in_addr_t(0x7F00_0001).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(descriptor, generic, length) == 0 && listen(descriptor, 16) == 0 && getsockname(descriptor, generic, &length) == 0
            }
        }
        try #require(bound)
        port = UInt16(bigEndian: address.sin_port)
        let paths = paths
        let isOver = isOver
        // Only this thread closes the socket: its number would go to somebody else while this one still waits on it.
        Thread.detachNewThread {
            defer { close(descriptor) }
            while true {
                var wait = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                while poll(&wait, 1, 50) == 0 { if isOver.withLock({ $0 }) { return } }
                let connection = accept(descriptor, nil, nil)
                guard connection >= 0 else { return }
                Thread.detachNewThread { Self.serve(connection, paths) }
            }
        }
    }

    func stop() { isOver.withLock { $0 = true } }

    private static func serve(_ connection: Int32, _ paths: MutexBox<[String]>) {
        defer { close(connection) }
        var bytes: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 4096)
        var head = "", body = ""
        while true {
            let text = String(decoding: bytes, as: UTF8.self)
            if let end = text.range(of: "\r\n\r\n") {
                (head, body) = (String(text[..<end.lowerBound]), String(text[end.upperBound...]))
                let size = head.lowercased().components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                if body.utf8.count >= size { break }
            }
            let count = recv(connection, &buffer, buffer.count, 0)
            guard count > 0 else { return }
            bytes += buffer.prefix(count)
        }
        let line = head.components(separatedBy: "\r\n").first ?? ""
        paths.withLock { $0.append(line) }
        #expect(!head.lowercased().contains("x-nocthly"), "no mark leaves the app")
        let (status, more, content) = answer(line, body)
        let reply = Array("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(content.utf8.count)\r\nConnection: close\r\n\(more)\r\n\(content)".utf8)
        _ = send(connection, reply, reply.count, 0)
        shutdown(connection, Int32(SHUT_WR))
        while recv(connection, &buffer, buffer.count, 0) > 0 {}
    }

    private static func answer(_ line: String, _ body: String) -> (String, String, String) {
        guard line.hasPrefix("POST ") else { return ("405 Method Not Allowed", "", "") }
        if line.contains("/old") { return ("307 Temporary Redirect", "Location: /mcp\r\n", "") }
        guard let message = try? JSONValue(parsing: body), let id = message["id"] else { return ("202 Accepted", "", "") }
        func reply(_ result: JSONValue) -> String { JSONValue.object(["jsonrpc": "2.0", "id": id, "result": result]).jsonString }
        switch message["method"]?.stringValue {
        case "initialize":
            return ("200 OK", "", reply([
                "protocolVersion": message["params"]?["protocolVersion"] ?? "", "capabilities": ["tools": [:]], "serverInfo": ["name": "s", "version": "1"],
            ]))
        case "tools/list": return ("200 OK", "", reply(["tools": [["name": "find", "inputSchema": ["type": "object"]], ["name": "gone", "inputSchema": ["type": "object"]]]]))
        case "tools/call" where message["params"]?["name"] == "find": return ("200 OK", "", reply(["content": [["type": "text", "text": "found"]]]))
        case "tools/call": return ("404 Not Found", "", reply(["content": [["type": "text", "text": "Calendar not found."]], "isError": true]))
        default: return ("200 OK", "", JSONValue.object(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "no such method"]]).jsonString)
        }
    }
}

@Suite(.serialized) struct RealRequestTests {
    private func session(_ path: String, of server: LoopbackMCP) async throws -> (session: ServerSession, tools: [ServerTool]) {
        let url = try #require(URL(string: "http://127.0.0.1:\(server.port)\(path)"))
        let config = ConnectionConfig(name: "s", transport: .http(url: url), auth: .none)
        let link = try await LinkOpener.live().open(LinkRequest(
            config: config, environment: [:], tokens: SecretTokenStorage(secrets: InMemorySecretStore(), connectionID: config.id), isInteractive: false, signsInFirst: false,
            openURL: { _ in }, onWaiting: { _ in }, confirmedCertificate: { _ in "" }
        ))
        return try await ServerSession.open(link, clientVersion: "1") {}
    }

    @Test func whatAToolSaysArrivesWithAnyNumber() async throws {
        let server = try LoopbackMCP()
        defer { server.stop() }
        let (session, tools) = try await session("/mcp", of: server)
        #expect(tools.map(\.name) == ["find", "gone"])
        #expect(ToolResult(callID: "1", try await session.call("find", arguments: [:])).text == "found")
        #if canImport(Security)
        let refused = ToolResult(callID: "2", try await session.call("gone", arguments: [:]))
        #expect(refused.isError && refused.text == "Calendar not found.")
        #endif
        await session.close()
    }

    @Test func aServerThatMovedIsFollowed() async throws {
        let server = try LoopbackMCP()
        defer { server.stop() }
        let (session, tools) = try await session("/old", of: server)
        #expect(tools.count == 2)
        #expect(server.paths.withLock { $0.contains("POST /old HTTP/1.1") && $0.contains("POST /mcp HTTP/1.1") })
        await session.close()
    }
}
