import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NocthlyCore
import Testing
@testable import NocthlyClipboard
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// A server on this machine that gives each connection its answer.
private final class LoopbackServer: Sendable {
    let port: UInt16
    let received = MutexBox<[String]>([])
    private let isOver = MutexBox(false)

    init(_ replies: [[String]]) throws {
        #if canImport(Glibc)
        let kind = Int32(SOCK_STREAM.rawValue)
        #else
        let kind = SOCK_STREAM
        #endif
        signal(SIGPIPE, SIG_IGN) // Who had enough closes while the server still writes.
        let descriptor = socket(AF_INET, kind, 0)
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
        guard !replies.isEmpty else {
            close(descriptor)
            return
        }
        let isOver = isOver
        // Only this thread closes the socket. Closed by somebody else, its number would go to the next server while this one still
        // waits on it, and would take the connection meant for that one.
        Thread.detachNewThread {
            defer { close(descriptor) }
            for pieces in replies {
                var wait = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                while poll(&wait, 1, 50) == 0 { if isOver.withLock({ $0 }) { return } }
                let connection = accept(descriptor, nil, nil)
                guard connection >= 0 else { return }
                var request: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 4096)
                while !String(decoding: request, as: UTF8.self).contains("\r\n\r\n") {
                    let count = recv(connection, &buffer, buffer.count, 0)
                    guard count > 0 else { break }
                    request += buffer.prefix(count)
                }
                let text = String(decoding: request, as: UTF8.self)
                received.withLock { $0.append(text) }
                for piece in pieces {
                    let bytes = Array(piece.utf8)
                    guard send(connection, bytes, bytes.count, 0) > 0 else { break }
                }
                // Reads what is left first: closing with unread data would reset the connection.
                shutdown(connection, Int32(SHUT_WR))
                while recv(connection, &buffer, buffer.count, 0) > 0 {}
                close(connection)
            }
        }
    }

    deinit { isOver.withLock { $0 = true } }

    func request(_ path: String) throws -> URLRequest { URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(port)\(path)"))) }
}

/// The requests of a preview as they are, to this process and never to the network.
@Suite(.serialized) struct LinkSessionTests {
    private final class Received: Sendable {
        let head = MutexBox<(status: Int, headers: [String: String])?>(nil)
        let body = MutexBox(Data())

        func take(_ arrival: LinkArrival) {
            switch arrival {
            case .head(let status, let headers): head.withLock { $0 = (status, headers) }
            case .body(let data): body.withLock { $0.append(data) }
            }
        }
    }

    @Test func theAnswerArrivesAsItIs() async throws {
        let server = try LoopbackServer([["HTTP/1.1 404 Not Found\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n", "<title>", "A</title>"]])
        let session = LinkSession(), received = Received()
        defer { session.close() }
        try await session.send(try server.request("/a")) { received.take($0); return true }
        #expect(received.head.withLock { $0?.status } == 404)
        #expect(received.head.withLock { $0?.headers["content-type"] } == "text/html")
        #expect(received.body.withLock { $0 } == Data("<title>A</title>".utf8))
    }

    @Test func aCookieIsNeverSentBack() async throws {
        let answer = ["HTTP/1.1 200 OK\r\nSet-Cookie: quem=voce; Path=/\r\nCache-Control: max-age=600\r\nContent-Length: 2\r\nConnection: close\r\n\r\n", "oi"]
        let server = try LoopbackServer([answer, answer]), session = LinkSession()
        defer { session.close() }
        for _ in 0..<2 { try await session.send(try server.request("/a")) { _ in true } }
        let requests = server.received.withLock { $0 }
        // The second one is not answered from memory either.
        #expect(requests.count == 2)
        #expect(!requests.contains { $0.lowercased().contains("cookie:") || $0.lowercased().contains("referer:") || $0.lowercased().contains("authorization:") })
    }

    @Test func whereASiteSendsIsOnlyTold() async throws {
        let server = try LoopbackServer([["HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:9/dentro\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"]])
        let session = LinkSession(), received = Received()
        defer { session.close() }
        try await session.send(try server.request("/a")) { received.take($0); return false }
        #expect(received.head.withLock { $0?.status } == 302)
        #expect(received.head.withLock { $0?.headers["location"] } == "http://127.0.0.1:9/dentro")
    }

    @Test func whoHadEnoughGetsNothingElse() async throws {
        let piece = String(repeating: "x", count: 1 << 16)
        let server = try LoopbackServer([["HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n"] + Array(repeating: piece, count: 400)])
        let session = LinkSession(), received = Received()
        defer { session.close() }
        try await session.send(try server.request("/a")) { arrival in
            received.take(arrival)
            return received.body.withLock { $0.isEmpty }
        }
        #expect(received.body.withLock { !$0.isEmpty && $0.count < 400 << 16 })
    }

    @Test func aServerThatIsNotThereIsAnError() async throws {
        let session = LinkSession()
        defer { session.close() }
        // Nobody listens on the port of a server that is gone.
        let request = try LoopbackServer([]).request("/a")
        await #expect(throws: URLError.self) { try await session.send(request) { _ in true } }
    }

    @Test func beingToldToStopEndsIt() async throws {
        let server = try LoopbackServer([[]]), session = LinkSession(), request = try server.request("/a")
        defer { session.close() }
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await session.send(request) { _ in true }
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }
}
