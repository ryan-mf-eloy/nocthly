import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Echoes every line back with the session's label, like a very small tool server.
private func echo(_ connection: BridgeConnection) {
    Thread.detachNewThread {
        defer { connection.close() }
        var splitter = CLILineSplitter()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(connection.readDescriptor, &buffer, buffer.count)
            guard count > 0 else { return }
            for line in splitter.append(buffer[..<count]) {
                let reply = Array("\(connection.session): \(line)\n".utf8)
                guard write(connection.writeDescriptor, reply, reply.count) == reply.count else { return }
            }
        }
    }
}

/// A plain client, to say things `nocthly-bridge` never would.
final class BridgeClient {
    let descriptor: Int32

    init(_ path: String) throws {
        let descriptor = try CLISystem.makeUnixSocket()
        self.descriptor = descriptor
        guard CLISystem.withSocketAddress(path, { connect(descriptor, $0, $1) }) == 0 else {
            throw CLISystem.failure("connect")
        }
        var limit = timeval()
        limit.tv_sec = 5
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    }

    deinit { close(descriptor) }

    func send(_ text: String) {
        let bytes = Array(text.utf8)
        _ = write(descriptor, bytes, bytes.count)
    }

    /// What arrives until `count` bytes or the end. An empty text means the other side closed.
    func receive(_ count: Int = 4096) -> String {
        var buffer = [UInt8](repeating: 0, count: count)
        let received = read(descriptor, &buffer, count)
        return String(decoding: buffer[..<max(0, received)], as: UTF8.self)
    }
}

@Suite("Bridge")
struct CLIBridgeTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString.prefix(8))")
    private var socketURL: URL { folder.appending(path: "bridge.sock") }

    private func listener(
        user: uid_t = geteuid(), timeout: Duration = .seconds(5),
        handler: @escaping @Sendable (BridgeConnection) -> Void = echo
    ) throws -> BridgeListener {
        let listener = BridgeListener(
            socketURL: socketURL, allowedUser: user, handshakeTimeout: timeout, handler: handler
        )
        try listener.start()
        return listener
    }

    private func finish(_ listener: BridgeListener) {
        listener.stop()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Built next to the tests by `swift build --build-tests`.
    private static let bridgeProgram: URL? = {
        let url = Bundle.module.bundleURL.deletingLastPathComponent().appending(path: "nocthly-bridge")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }()

    private func startBridge(_ command: BridgeCommand) throws -> ProcessChannel {
        try ProcessChannel(ProcessLaunch(
            executable: URL(filePath: command.path), arguments: command.arguments, environment: command.environment
        ))
    }

    @Test(.enabled(if: bridgeProgram != nil)) func endToEnd() async throws {
        let listener = try listener()
        defer { finish(listener) }
        let program = try #require(Self.bridgeProgram)
        let first = try startBridge(listener.command(bridge: program, session: "chat 1"))
        let second = try startBridge(listener.command(bridge: program, session: "chat 2"))
        try await first.send(#"{"method":"initialize"}"#)
        try await second.send("hello")
        #expect(try await first.nextLine() == #"chat 1: {"method":"initialize"}"#)
        #expect(try await second.nextLine() == "chat 2: hello")

        let long = String(repeating: "é", count: 200_000)
        try await first.send(long)
        #expect(try await first.nextLine() == "chat 1: \(long)")

        first.closeInput()
        #expect(try await first.nextLine() == nil)
        #expect(await first.waitForExit() == .code(0))
        #expect(second.errorTail.isEmpty)
        listener.stop()
        #expect(await second.waitForExit() == .code(0))
    }

    @Test(.enabled(if: bridgeProgram != nil)) func theProgramEndsWhenItCannotHelp() async throws {
        let program = try #require(Self.bridgeProgram)
        let alone = try startBridge(BridgeCommand(path: program.path))
        #expect(await alone.waitForExit() == .code(64))

        let listener = try listener()
        defer { finish(listener) }
        var command = listener.command(bridge: program, session: "chat")
        command.environment[BridgeListener.tokenVariable] = "wrong"
        let refused = try startBridge(command)
        #expect(try await refused.nextLine() == nil)
        #expect(await refused.waitForExit() == .code(0))

        command.environment[BridgeListener.socketVariable] = "/nonexistent/bridge.sock"
        let lost = try startBridge(command)
        #expect(await lost.waitForExit() == .code(69))
        #expect(!lost.errorTail.contains("wrong"))
    }

    @Test func aTokenWorksOnceAndLeavesTheRestOfTheStreamAlone() throws {
        let listener = try listener()
        defer { finish(listener) }
        let token = listener.issueToken(session: "chat")
        #expect(token.count == 64)
        #expect(token != listener.issueToken(session: "chat"))

        let first = try BridgeClient(socketURL.path)
        first.send("\(token)\nping\n")
        #expect(first.receive() == "chat: ping\n")
        let second = try BridgeClient(socketURL.path)
        second.send("\(token)\nping\n")
        #expect(second.receive().isEmpty)

        let reusable = listener.issueToken(session: "again", uses: 2)
        for _ in 0..<2 {
            let client = try BridgeClient(socketURL.path)
            client.send("\(reusable)\nping\n")
            #expect(client.receive() == "again: ping\n")
        }
    }

    @Test func badTokensAreTurnedAway() async throws {
        let listener = try listener(timeout: .milliseconds(80)) { _ in Issue.record("nobody should get in") }
        defer { finish(listener) }
        let token = listener.issueToken(session: "chat")
        let expired = listener.issueToken(session: "chat", lifetime: .zero)
        let turn = UUID()
        let revoked = ToolHub.$servedTurn.withValue(turn) { listener.issueToken(session: "chat") }
        listener.revokeTokens(turn: turn)
        let tooLong = String(repeating: "a", count: 300)
        for line in ["\n", "\(token.dropLast())\n", "\(token)x\n", "\(expired)\n", "\(revoked)\n", tooLong] {
            let client = try BridgeClient(socketURL.path)
            client.send(line)
            #expect(client.receive().isEmpty)
        }
        // Someone who never says anything is cut off.
        #expect(try BridgeClient(socketURL.path).receive().isEmpty)
    }

    @Test(.timeLimit(.minutes(2))) func aConnectionBelongsToTheTurnThatAskedForItsToken() async throws {
        let (served, serve) = AsyncStream.makeStream(of: UUID?.self)
        let listener = try listener { connection in
            Task {
                serve.yield(ToolHub.servedTurn)
                connection.close()
            }
        }
        defer { finish(listener) }
        let turn = UUID()
        let tokens = [ToolHub.$servedTurn.withValue(turn) { listener.issueToken(session: "a") }, listener.issueToken(session: "b")]
        // Awaited, not read from the socket: a blocked thread could be the one the handler's task is waiting for.
        var turns = served.makeAsyncIterator()
        for (token, expected) in zip(tokens, [turn, nil]) {
            let client = try BridgeClient(socketURL.path)
            client.send("\(token)\n")
            #expect(try #require(await turns.next()) == expected)
            withExtendedLifetime(client) {}
        }
    }

    @Test func otherUsersAreTurnedAway() throws {
        let listener = try listener(user: geteuid() + 1) { _ in Issue.record("nobody should get in") }
        defer { finish(listener) }
        let client = try BridgeClient(socketURL.path)
        client.send("\(listener.issueToken(session: "chat"))\nping\n")
        #expect(client.receive().isEmpty)
    }

    @Test func theSocketIsPrivateAndRemovedAtTheEnd() throws {
        let listener = try listener()
        defer { finish(listener) }
        func mode(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
        #expect(try mode(socketURL) == 0o600)
        #expect(try mode(folder) == 0o700)
        try listener.start()
        listener.stop()
        #expect(!FileManager.default.fileExists(atPath: socketURL.path))
        try listener.start()
        #expect(FileManager.default.fileExists(atPath: socketURL.path))
    }

    @Test func aSocketLeftByACrashIsReplaced() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stale = try CLISystem.makeUnixSocket()
        #expect(CLISystem.withSocketAddress(socketURL.path, { bind(stale, $0, $1) }) == 0)
        close(stale)
        #expect(FileManager.default.fileExists(atPath: socketURL.path))

        let listener = try listener()
        defer { finish(listener) }
        let client = try BridgeClient(socketURL.path)
        client.send("\(listener.issueToken(session: "new"))\nping\n")
        #expect(client.receive() == "new: ping\n")

        // A living one is not.
        #expect(throws: BridgeError.alreadyRunning) { try self.listener() }
        #expect(FileManager.default.fileExists(atPath: socketURL.path))
    }

    @Test func anythingElseInTheWayIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "notes".write(to: socketURL, atomically: true, encoding: .utf8)
        #expect(throws: BridgeError.pathOccupied(socketURL.path)) { try listener() }
        #expect(try String(contentsOf: socketURL, encoding: .utf8) == "notes")
    }

    @Test func longPathsAreRefusedAndAvoided() {
        let long = URL(filePath: "/tmp/" + String(repeating: "a", count: 120))
        let listener = BridgeListener(socketURL: long.appending(path: "bridge.sock")) { _ in }
        #expect(throws: BridgeError.self) { try listener.start() }
        #expect(BridgeListener.defaultSocketURL(in: long).path.utf8.count <= CLISystem.socketPathLimit)
        #expect(BridgeListener.defaultSocketURL(in: folder) == socketURL)
    }

    @Test func comparesTokensInFull() {
        #expect(BridgeListener.isEqual([1, 2, 3], [1, 2, 3]))
        #expect(!BridgeListener.isEqual([1, 2, 4], [1, 2, 3]))
        #expect(!BridgeListener.isEqual([1, 2], [1, 2, 3]))
        #expect(!BridgeListener.isEqual([1, 2, 3, 4], [1, 2, 3]))
        #expect(!BridgeListener.isEqual([], [1]))
    }

    @Test func printingACommandHidesItsToken() {
        #expect(!"\(FakeCLI.bridge)".contains("test-token-123"))
        #expect(!String(reflecting: FakeCLI.bridge).contains("test-token-123"))
    }
}
