import Foundation
import NocthlyCore

#if canImport(Darwin)
import Darwin
import Dispatch
#else
// Dispatch sources are Sendable on Apple platforms, but not declared so elsewhere.
@preconcurrency import Dispatch
#endif
#if canImport(Glibc)
import Glibc
#endif

/// Receives one OAuth redirect on 127.0.0.1, at a port the system picks.
///
/// Anything else that reaches the port gets an error and changes nothing, so another program or page on this Mac
/// cannot end the sign-in: only a request with the right `state` does.
final class LoopbackListener: Sendable {
    enum Outcome: Sendable {
        case redirect(URL)
        case refused(String?)
    }

    private struct State {
        var expected: String?
        var answer: URL?
        var issuer: String?
        var outcome: Outcome?
        var waiter: CheckedContinuation<Outcome, any Error>?
        var isClosed = false
    }

    static let path = "/callback"
    private static let headLimit = 16 * 1024

    let port: UInt16
    private let host: String
    private let path: String
    private let state = MutexBox(State())
    private let source: any DispatchSourceRead

    /// - Parameters:
    ///   - host: the name of this Mac in the address: Microsoft takes any port only of `localhost`.
    ///   - path: empty for an address that ends with the port.
    init(host: String = "127.0.0.1", path: String = LoopbackListener.path) throws {
        self.host = host
        self.path = path
        let descriptor = try Self.openSocket()
        do {
            port = try Self.boundPort(descriptor)
        } catch {
            closeDescriptor(descriptor)
            throw error
        }
        let queue = DispatchQueue(label: "app.nocthly.sign-in")
        source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setCancelHandler { closeDescriptor(descriptor) }
        source.setEventHandler { [weak self] in
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { return }
            _ = fcntl(client, F_SETFL, 0)
            Self.setDeadline(client)
            // Browsers open spare connections and leave them silent, so none may hold up the others.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                defer { closeDescriptor(client) }
                self?.answer(client)
            }
        }
        source.activate()
    }

    deinit { close() }

    var redirectURI: URL {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = Int(port)
        components.path = path
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// Starts accepting the redirect that carries `expected` as its `state`. Call it before the browser opens: a
    /// person already signed in is back in an instant.
    func expect(state expected: String, issuer: String? = nil) {
        state.withLock { ($0.expected, $0.issuer) = (expected, issuer) }
    }

    /// What came with the redirect, for a service that says more than whether it worked.
    var answer: URL? { state.withLock { $0.answer } }

    /// Waits for the expected redirect. Ends early on cancellation or `close()`.
    func waitForRedirect() async throws -> Outcome {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let ready: Result<Outcome, any Error>? = state.withLock { state in
                    if state.isClosed || Task.isCancelled { return .failure(CancellationError()) }
                    if let outcome = state.outcome { return .success(outcome) }
                    state.waiter = continuation
                    return nil
                }
                if let ready { continuation.resume(with: ready) }
            }
        } onCancel: {
            close()
        }
    }

    func close() {
        let waiter = state.withLock { state -> CheckedContinuation<Outcome, any Error>? in
            guard !state.isClosed else { return nil }
            state.isClosed = true
            source.cancel()
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(throwing: CancellationError())
    }

    // MARK: HTTP

    private func answer(_ client: Int32) {
        guard let head = Self.readHead(client) else { return }
        guard let url = Self.requestedURL(head, port: port, path: path.isEmpty ? "/" : path) else {
            Self.send(client, status: "404 Not Found", page: "")
            return
        }
        let (expected, issuer) = state.withLock { ($0.expected, $0.issuer) }
        guard let expected, let outcome = Self.outcome(of: url, state: expected, issuer: issuer) else {
            Self.send(client, status: "400 Bad Request", page: "")
            return
        }
        // Answer before resuming: the listener may be gone right after.
        Self.send(client, status: "200 OK", page: Self.page(for: outcome))
        let waiter = state.withLock { state -> CheckedContinuation<Outcome, any Error>? in
            state.outcome = outcome
            state.answer = url
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: outcome)
    }

    /// The URL of a request line such as `GET /callback?code=1 HTTP/1.1`, if it is for the callback.
    static func requestedURL(_ head: String, port: UInt16, path: String = path) -> URL? {
        guard let line = head.split(whereSeparator: \.isNewline).first else { return nil }
        let words = line.split(separator: " ")
        guard words.count == 3, words[0] == "GET", words[1].hasPrefix("/"), !words[1].hasPrefix("//"),
            let url = URL(string: "http://127.0.0.1:\(port)\(words[1])"), url.path == path
        else { return nil }
        return url
    }

    /// `nil` when the request does not belong to this sign-in.
    static func outcome(of url: URL, state: String, issuer: String? = nil) -> Outcome? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard !state.isEmpty, value("state") == state else { return nil }
        if let error = value("error") {
            // The words of another server must not be shown (RFC 9207). The SDK checks this only when there is a code.
            if let issuer, let sender = value("iss"), trimmed(sender) != trimmed(issuer) {
                return .refused(L("a resposta veio de outro servidor.", "the answer came from another server."))
            }
            let reason = value("error_description")?.replacingOccurrences(of: "+", with: " ")
            return .refused(error == "access_denied" ? nil : String((reason ?? error).prefix(200)))
        }
        return .redirect(url)
    }

    private static func trimmed(_ address: String) -> String { address.hasSuffix("/") ? String(address.dropLast()) : address }

    private static func page(for outcome: Outcome) -> String {
        let (title, detail) = switch outcome {
        case .redirect:
            (L("Tudo certo", "All set"), L("Pode fechar esta aba e voltar ao Nocthly.", "You can close this tab and return to Nocthly."))
        case .refused:
            (L("Login não concluído", "Sign-in not finished"),
             L("Nada foi conectado. Volte ao Nocthly para tentar de novo.", "Nothing was connected. Return to Nocthly to try again."))
        }
        return """
            <!DOCTYPE html><html lang="\(AppLanguage.current.rawValue)"><meta charset="utf-8">\
            <meta name="viewport" content="width=device-width"><title>\(title)</title>\
            <style>:root{color-scheme:light dark}body{font:16px -apple-system,system-ui,sans-serif;display:grid;\
            place-content:center;min-height:90vh;text-align:center}h1{font-size:22px;margin:0 0 8px}p{margin:0;opacity:.7}</style>\
            <h1>\(title)</h1><p>\(detail)</p></html>
            """
    }

    private static func send(_ client: Int32, status: String, page: String) {
        let response = """
            HTTP/1.1 \(status)\r
            Content-Type: text/html; charset=utf-8\r
            Content-Length: \(page.utf8.count)\r
            Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'\r
            Referrer-Policy: no-referrer\r
            Cache-Control: no-store\r
            Connection: close\r
            \r
            \(page)
            """
        #if canImport(Darwin)
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif
        var bytes = Array(response.utf8)[...]
        while !bytes.isEmpty {
            let count = bytes.withUnsafeBytes { sendBytes(client, $0.baseAddress, $0.count, flags) }
            guard count > 0 else { return }
            bytes = bytes.dropFirst(count)
        }
    }

    private static func readHead(_ client: Int32) -> String? {
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        while bytes.count < headLimit {
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            bytes += buffer[..<count]
            let head = String(decoding: bytes, as: UTF8.self)
            if head.contains("\r\n\r\n") { return head }
        }
        return nil
    }

    // MARK: Socket

    private static func setDeadline(_ client: Int32) {
        var deadline = timeval()
        deadline.tv_sec = 10
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &deadline, size)
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &deadline, size)
        #if canImport(Darwin)
        // A browser that hung up must not kill the app with SIGPIPE.
        var isOn: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    private static func openSocket() throws -> Int32 {
        #if canImport(Darwin)
        let kind = SOCK_STREAM
        #else
        let kind = Int32(SOCK_STREAM.rawValue)
        #endif
        let descriptor = socket(AF_INET, kind, 0)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        // A child process must not inherit the port.
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        // A caller that hangs up before it is accepted must not leave `accept` waiting for the next one.
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)

        var address = sockaddr_in()
        #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(descriptor, 8) == 0 else {
            let code = errno
            closeDescriptor(descriptor)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
        return descriptor
    }

    private static func boundPort(_ descriptor: Int32) throws -> UInt16 {
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard result == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        return UInt16(bigEndian: address.sin_port)
    }
}

// Outside the class, where `close` means the system call.
private func closeDescriptor(_ descriptor: Int32) {
    _ = close(descriptor)
}

private func sendBytes(_ descriptor: Int32, _ bytes: UnsafeRawPointer?, _ count: Int, _ flags: Int32) -> Int {
    send(descriptor, bytes, count, flags)
}
