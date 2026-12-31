import Foundation
import NocthlyCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum BridgeError: LocalizedError, Hashable, Sendable {
    case pathTooLong(String)
    /// Another running copy of the app is listening there.
    case alreadyRunning
    /// Something that is not a socket is in the way.
    case pathOccupied(String)
    case system(String)

    public var errorDescription: String? {
        switch self {
        case .pathTooLong(let path): L("O caminho \(path) é longo demais.", "The path \(path) is too long.")
        case .alreadyRunning: L("Outra cópia do Nocthly está aberta.", "Another copy of Nocthly is open.")
        case .pathOccupied(let path): L("Há outro arquivo no lugar de \(path).", "Another file is in the place of \(path).")
        case .system(let message): message
        }
    }
}

/// One accepted connection from `nocthly-bridge`. Whoever receives it serves the tool protocol on the two
/// descriptors and calls `close` when done; the descriptors must not be closed any other way.
public final class BridgeConnection: Sendable {
    /// Bytes from the command-line app.
    public let readDescriptor: Int32
    /// Bytes to the command-line app. A duplicate of the same socket.
    public let writeDescriptor: Int32
    /// The label the token was issued for.
    public let session: String
    private let isOpen = MutexBox(true)
    private let onClose: @Sendable (BridgeConnection) -> Void

    fileprivate init(
        read: Int32, write: Int32, session: String, onClose: @escaping @Sendable (BridgeConnection) -> Void
    ) {
        readDescriptor = read
        writeDescriptor = write
        self.session = session
        self.onClose = onClose
    }

    /// Closes both descriptors. Safe to call more than once.
    public func close() {
        let wasOpen = isOpen.withLock { isOpen in
            guard isOpen else { return false }
            isOpen = false
            closeDescriptor(readDescriptor)
            closeDescriptor(writeDescriptor)
            return true
        }
        if wasOpen { onClose(self) }
    }

    /// Ends the conversation without freeing the descriptors, so a reader blocked on them sees the end.
    public func disconnect() {
        isOpen.withLock { isOpen in
            if isOpen { _ = shutdown(readDescriptor, Int32(SHUT_RDWR)) }
        }
    }
}

private func closeDescriptor(_ descriptor: Int32) { _ = close(descriptor) }

/// The app's side of the bridge: a Unix socket only this user can open, and only with a token issued here.
///
/// A connection is accepted when the socket's file permissions allow it, the process on the other end belongs to
/// the same user and its first line is a valid token. Everything else is closed without a word.
public final class BridgeListener: Sendable {
    /// Read by `nocthly-bridge`.
    public static let socketVariable = "NOCTHLY_BRIDGE_SOCKET"
    public static let tokenVariable = "NOCTHLY_BRIDGE_TOKEN"

    private static let tokenLineLimit = 256
    private static let pendingLimit = 16

    private struct Token: Sendable {
        var value: String
        var session: String
        /// The turn that asked for the token. See `ToolHub.servedTurn`.
        var turn: UUID?
        var usesLeft: Int
        var expiresAt: ContinuousClock.Instant
    }

    private struct Listening: Sendable {
        var wake: Int32
        var device: UInt64
        var file: UInt64
    }

    private struct State: Sendable {
        var tokens: [Token] = []
        var listening: Listening?
        var connections: [ObjectIdentifier: BridgeConnection] = [:]
    }

    public let socketURL: URL
    private let handler: @Sendable (BridgeConnection) -> Void
    private let onFailure: @Sendable (any Error) -> Void
    private let allowedUser: uid_t
    private let handshakeTimeout: Duration
    private let state = MutexBox(State())
    /// One attempt to start at a time. Holds the failure `onFailure` already heard about.
    private let starting = MutexBox<String?>(nil)

    /// - Parameters:
    ///   - onFailure: hears why a turn that needed the bridge goes on without it, once for each reason.
    ///   - handler: called on the listener's own thread for each accepted connection. It must return quickly: start a
    ///     task to serve the connection. Not a detached one, or `ToolHub` cannot tell which turn the calls belong to.
    public convenience init(
        socketURL: URL, onFailure: @escaping @Sendable (any Error) -> Void = { _ in },
        handler: @escaping @Sendable (BridgeConnection) -> Void
    ) {
        self.init(
            socketURL: socketURL, allowedUser: geteuid(), handshakeTimeout: .seconds(5), onFailure: onFailure, handler: handler
        )
    }

    init(
        socketURL: URL, allowedUser: uid_t, handshakeTimeout: Duration,
        onFailure: @escaping @Sendable (any Error) -> Void = { _ in }, handler: @escaping @Sendable (BridgeConnection) -> Void
    ) {
        self.socketURL = socketURL
        self.allowedUser = allowedUser
        self.handshakeTimeout = handshakeTimeout
        self.onFailure = onFailure
        self.handler = handler
    }

    /// `bridge.sock` inside the app's folder, or in the user's private temporary folder when that path is too long
    /// for a socket.
    public static func defaultSocketURL(in folder: URL) -> URL {
        let preferred = folder.appending(path: "bridge.sock")
        if preferred.path.utf8.count <= CLISystem.socketPathLimit { return preferred }
        return FileManager.default.temporaryDirectory.appending(path: "nocthly-\(geteuid()).sock")
    }

    // MARK: - Tokens

    /// A new random token. It works once unless `uses` says otherwise, and not after `lifetime`.
    public func issueToken(session: String, uses: Int = 1, lifetime: Duration = .seconds(3600)) -> String {
        var random = SystemRandomNumberGenerator()
        let value = (0..<4).map { _ in
            let part = String(random.next() as UInt64, radix: 16)
            return String(repeating: "0", count: 16 - part.count) + part
        }.joined()
        let token = Token(
            value: value, session: session, turn: ToolHub.servedTurn, usesLeft: uses, expiresAt: .now + lifetime
        )
        state.withLock { state in
            state.tokens.removeAll { $0.expiresAt <= .now }
            state.tokens.append(token)
        }
        return value
    }

    /// Makes every unused token of a turn worthless. The connections it already opened stay, but no tool answers them.
    func revokeTokens(turn: UUID) {
        state.withLock { $0.tokens.removeAll { $0.turn == turn } }
    }

    /// The command to give a command-line backend: the `nocthly-bridge` program with a fresh token.
    public func command(bridge: URL, session: String, uses: Int = 1) -> BridgeCommand {
        BridgeCommand(path: bridge.path, environment: [
            Self.socketVariable: socketURL.path, Self.tokenVariable: issueToken(session: session, uses: uses),
        ])
    }

    /// Compares against every token in full, so the time taken says nothing about how close a guess was.
    private func redeem(_ candidate: [UInt8]) -> Token? {
        state.withLock { state in
            var match: Int?
            for (index, token) in state.tokens.enumerated() {
                if Self.isEqual(candidate, Array(token.value.utf8)), token.expiresAt > .now { match = index }
            }
            guard let match else { return nil }
            let token = state.tokens[match]
            state.tokens[match].usesLeft -= 1
            if state.tokens[match].usesLeft <= 0 { state.tokens.remove(at: match) }
            return token
        }
    }

    static func isEqual(_ first: [UInt8], _ second: [UInt8]) -> Bool {
        var difference = UInt8(first.count == second.count ? 0 : 1)
        for index in second.indices {
            difference |= second[index] ^ (index < first.count ? first[index] : 0)
        }
        return difference == 0
    }

    // MARK: - Listening

    /// Whether a command-line app can reach the tools now. Tries to start again when it could not before.
    func isReady() -> Bool {
        do {
            try start()
            return true
        } catch {
            let isNew = starting.withLock { known in
                defer { known = error.localizedDescription }
                return known != error.localizedDescription
            }
            if isNew { onFailure(error) }
            return false
        }
    }

    /// Starts listening. Replaces a socket file left by a run that ended badly.
    public func start() throws {
        try starting.withLock { known in
            guard state.withLock({ $0.listening == nil }) else { return }
            try open()
            known = nil
        }
    }

    private func open() throws {
        let path = socketURL.path
        guard path.utf8.count <= CLISystem.socketPathLimit else { throw BridgeError.pathTooLong(path) }
        do {
            try FileManager.default.createDirectory(
                at: socketURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try Self.removeStaleSocket(at: path)
            let descriptor = try CLISystem.makeUnixSocket()
            do {
                try listen(on: descriptor, path: path)
            } catch {
                closeDescriptor(descriptor)
                throw error
            }
        } catch let error as CLISystem.Failure {
            throw BridgeError.system(error.description)
        } catch let error as CocoaError {
            throw BridgeError.system(error.localizedDescription)
        }
    }

    private func listen(on descriptor: Int32, path: String) throws {
        guard CLISystem.withSocketAddress(path, { bind(descriptor, $0, $1) }) == 0 else {
            throw CLISystem.failure("bind")
        }
        // Nobody can connect before `listen`, so there is no moment with looser permissions.
        guard chmod(path, 0o600) == 0 else {
            let error = CLISystem.failure("chmod")
            unlink(path)
            throw error
        }
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & 0o777 == 0o600 else {
            unlink(path)
            throw BridgeError.system("bridge.sock: \(L("permissões erradas", "wrong permissions"))")
        }
        CLISystem.setNonBlocking(descriptor)
        #if canImport(Darwin)
        let result = Darwin.listen(descriptor, 8)
        #else
        let result = Glibc.listen(descriptor, 8)
        #endif
        guard result == 0 else {
            let error = CLISystem.failure("listen")
            unlink(path)
            throw error
        }
        let wake: (read: Int32, write: Int32)
        do { wake = try CLISystem.makePipe() } catch {
            unlink(path)
            throw error
        }
        CLISystem.setNonBlocking(wake.write)
        CLISystem.ignoreBrokenPipe(wake.write)
        let listening = Listening(wake: wake.write, device: Self.number(info.st_dev), file: Self.number(info.st_ino))
        state.withLock { $0.listening = listening }
        let thread = Thread { [self] in acceptLoop(descriptor, wake: wake.read) }
        thread.name = "nocthly.bridge"
        thread.start()
    }

    /// Stops accepting, ends the open connections, forgets every token and removes the socket file.
    public func stop() {
        let (listening, connections) = state.withLock { state in
            defer {
                state.listening = nil
                state.tokens = []
            }
            return (state.listening, Array(state.connections.values))
        }
        connections.forEach { $0.disconnect() }
        guard let listening else { return }
        var info = stat()
        let path = socketURL.path
        // Only our own file: another copy of the app may have replaced it.
        if lstat(path, &info) == 0, Self.number(info.st_dev) == listening.device,
            Self.number(info.st_ino) == listening.file {
            unlink(path)
        }
        closeDescriptor(listening.wake)
    }

    private static func number(_ value: some BinaryInteger) -> UInt64 { UInt64(truncatingIfNeeded: value) }

    private static func removeStaleSocket(at path: String) throws {
        var info = stat()
        guard lstat(path, &info) == 0 else { return }
        guard info.st_mode & S_IFMT == S_IFSOCK else { throw BridgeError.pathOccupied(path) }
        let probe = try CLISystem.makeUnixSocket()
        defer { closeDescriptor(probe) }
        CLISystem.setNonBlocking(probe)
        let result = CLISystem.withSocketAddress(path) { connect(probe, $0, $1) }
        // A full queue also means someone is there.
        if result == 0 || errno == EAGAIN || errno == EINPROGRESS { throw BridgeError.alreadyRunning }
        guard unlink(path) == 0 else { throw CLISystem.failure("unlink") }
    }

    // MARK: - Accepting

    private struct Handshake {
        var descriptor: Int32
        var line: [UInt8] = []
        var deadline: ContinuousClock.Instant
    }

    private enum HandshakeStep { case waiting, refused, accepted(Token) }

    /// Sleeps in `poll` until someone connects. Ends when `stop` closes the other end of the wake pipe.
    private func acceptLoop(_ listener: Int32, wake: Int32) {
        var pending: [Handshake] = []
        defer {
            for descriptor in pending.map(\.descriptor) + [listener, wake] { closeDescriptor(descriptor) }
        }
        while true {
            var descriptors = [wake, listener].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            if pending.count >= Self.pendingLimit { descriptors[1].events = 0 }
            descriptors += pending.map { pollfd(fd: $0.descriptor, events: Int16(POLLIN), revents: 0) }
            CLISystem.wait(&descriptors, until: pending.map(\.deadline).min())
            if descriptors[0].revents != 0 { return }

            pending = pending.enumerated().compactMap { index, handshake in
                var handshake = handshake
                let step = descriptors[index + 2].revents == 0 ? .waiting : advance(&handshake)
                switch step {
                case .waiting where handshake.deadline > .now: return handshake
                case .waiting, .refused: closeDescriptor(handshake.descriptor)
                case .accepted(let token): accept(handshake.descriptor, token)
                }
                return nil
            }
            if descriptors[1].revents != 0 {
                if let descriptor = acceptConnection(listener) {
                    pending.append(Handshake(descriptor: descriptor, deadline: .now + handshakeTimeout))
                } else {
                    // With no descriptors left, whoever is waiting stays in the queue and `poll` returns at once.
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
        }
    }

    private func acceptConnection(_ listener: Int32) -> Int32? {
        let descriptor = CLISystem.descriptors.withLock { _ in
            let descriptor = Self.systemAccept(listener)
            if descriptor >= 0 { CLISystem.closeOnExec(descriptor) }
            return descriptor
        }
        guard descriptor >= 0 else { return nil }
        guard CLISystem.peerUser(of: descriptor) == allowedUser else {
            closeDescriptor(descriptor)
            return nil
        }
        CLISystem.ignoreBrokenPipe(descriptor)
        CLISystem.setNonBlocking(descriptor)
        return descriptor
    }

    private static func systemAccept(_ listener: Int32) -> Int32 {
        #if canImport(Darwin)
        Darwin.accept(listener, nil, nil)
        #else
        Glibc.accept(listener, nil, nil)
        #endif
    }

    /// Reads the token line one byte at a time: what follows it belongs to the tool protocol.
    private func advance(_ handshake: inout Handshake) -> HandshakeStep {
        var byte: UInt8 = 0
        while true {
            let count = read(handshake.descriptor, &byte, 1)
            if count < 0 { return errno == EAGAIN || errno == EINTR ? .waiting : .refused }
            if count == 0 { return .refused }
            if byte == 0x0A { return redeem(handshake.line).map { .accepted($0) } ?? .refused }
            handshake.line.append(byte)
            if handshake.line.count > Self.tokenLineLimit { return .refused }
        }
    }

    private func accept(_ descriptor: Int32, _ token: Token) {
        CLISystem.setNonBlocking(descriptor, false)
        let copy = CLISystem.descriptors.withLock { _ in
            let copy = dup(descriptor)
            if copy >= 0 { CLISystem.closeOnExec(copy) }
            return copy
        }
        guard copy >= 0 else { return closeDescriptor(descriptor) }
        let connection = BridgeConnection(read: descriptor, write: copy, session: token.session) { [weak self] connection in
            self?.state.withLock { $0.connections[ObjectIdentifier(connection)] = nil }
        }
        let isListening = state.withLock { state in
            guard state.listening != nil else { return false }
            state.connections[ObjectIdentifier(connection)] = connection
            return true
        }
        guard isListening else { return connection.close() }
        // Inherited by the task the handler starts to serve the connection.
        ToolHub.$servedTurn.withValue(token.turn) { handler(connection) }
    }
}
