import Foundation
import NocthlyCore
import Testing
@testable import NocthlyAgents
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// A server on this machine that answers each connection with prepared pieces.
private final class LoopbackServer: Sendable {
    let port: UInt16
    let received = MutexBox<[String]>([])
    private let listener: Int32

    init(_ replies: [[String]]) throws {
        #if canImport(Glibc)
        let kind = Int32(SOCK_STREAM.rawValue)
        #else
        let kind = SOCK_STREAM
        #endif
        signal(SIGPIPE, SIG_IGN) // A cancelled client closes while the server still writes.
        let descriptor = socket(AF_INET, kind, 0)
        listener = descriptor
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = in_addr_t(0x7F00_0001).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(descriptor, generic, length) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, generic, &length) == 0
            }
        }
        try #require(bound)
        port = UInt16(bigEndian: address.sin_port)
        let received = received
        Thread.detachNewThread {
            for pieces in replies {
                let connection = accept(descriptor, nil, nil)
                guard connection >= 0 else { return }
                var request: [UInt8] = []
                var buffer = [UInt8](repeating: 0, count: 4096)
                while !String(decoding: request, as: UTF8.self).contains("\r\n\r\n") {
                    let count = recv(connection, &buffer, buffer.count, 0)
                    guard count > 0 else { break }
                    request += buffer.prefix(count)
                }
                let text = String(decoding: request, as: UTF8.self)
                received.withLock { $0.append(text) }
                for piece in pieces {
                    let bytes = Array(piece.utf8)
                    _ = send(connection, bytes, bytes.count, 0)
                    usleep(5000)
                }
                // Reads what is left first: closing with unread data would reset the connection.
                shutdown(connection, Int32(SHUT_WR))
                while recv(connection, &buffer, buffer.count, 0) > 0 {}
                close(connection)
            }
        }
    }

    deinit { close(listener) }

    func url(_ path: String) throws -> URL { try #require(URL(string: "http://127.0.0.1:\(port)\(path)")) }
}

/// Only talks to this process, never to the network.
@Suite(.serialized) struct URLSessionHTTPTransportTests {
    @Test func streamsTheBodyAsItArrives() async throws {
        let server = try LoopbackServer([["HTTP/1.1 200 OK\r\nX-Test: Yes\r\nConnection: close\r\n\r\n", "data: a\n", "\ndata: b\n\n"]])
        let request = HTTPTransportRequest(method: "POST", url: try server.url("/v1"), headers: ["x-api-key": "k"], body: Data("oi".utf8))
        let response = try await URLSessionHTTPTransport().send(request)
        #expect(response.status == 200)
        #expect(response.headers["x-test"] == "Yes")
        #expect(String(decoding: try await response.data(), as: UTF8.self) == "data: a\n\ndata: b\n\n")
        let sent = try #require(server.received.withLock { $0.first })
        #expect(sent.hasPrefix("POST /v1 HTTP/1.1"))
        #expect(sent.lowercased().contains("x-api-key: k"))
    }

    @Test func doesNotFollowRedirectsWithTheKey() async throws {
        let server = try LoopbackServer([["HTTP/1.1 302 Found\r\nLocation: /elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"]])
        let response = try await URLSessionHTTPTransport().send(HTTPTransportRequest(url: try server.url("/v1"), headers: ["x-api-key": "k"]))
        #expect(response.status == 302)
        #expect(server.received.withLock { $0.count } == 1)
    }

    @Test func aFailedConnectionIsANetworkError() async throws {
        let url = try #require(URL(string: "http://127.0.0.1:1/"))
        do {
            _ = try await URLSessionHTTPTransport().send(HTTPTransportRequest(url: url, idleTimeout: 5))
            Issue.record("Expected an error")
        } catch AgentError.network {}
    }

    @Test func cancellingEndsTheRequest() async throws {
        let server = try LoopbackServer([["HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n", "x"], []])
        let transport = URLSessionHTTPTransport()
        let request = HTTPTransportRequest(url: try server.url("/v1"))
        let task = Task { try await transport.send(request) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
