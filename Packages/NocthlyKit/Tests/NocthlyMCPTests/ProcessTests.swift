import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

@Suite struct ProcessTests {
    /// A minimal MCP server in the only language every machine has.
    private static let server = #"""
        #!/bin/sh
        echo "starting with $SECRET" >&2
        while IFS= read -r line; do
          id=$(printf '%s' "$line" | sed -n -E 's/.*"id":("[^"]*"|[0-9]+).*/\1/p')
          case "$line" in
            *'"initialize"'*) result='{"protocolVersion":"2025-06-18","capabilities":{"tools":{}},"serverInfo":{"name":"sh","version":"1"}}' ;;
            *'tools/list"'*) result='{"tools":[{"name":"env","inputSchema":{"type":"object"}},{"name":"crash","inputSchema":{"type":"object"}}]}' ;;
            *'tools/call"'*'"crash"'*|*'"crash"'*'tools/call"'*) echo "out of memory, key $SECRET" >&2; exit 3 ;;
            *'tools/call"'*|*'"tools\/call"'*) result="{\"content\":[{\"type\":\"text\",\"text\":\"$SECRET $NOCTHLY_LEAK $HOME\"}]}" ;;
            *) [ -n "$id" ] && printf '{"jsonrpc":"2.0","id":%s,"error":{"code":-32601,"message":"no"}}\n' "$id"; continue ;;
          esac
          [ -n "$id" ] && printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$result"
        done
        """#

    /// Run it through `/bin/sh`: a file just written may still be busy in a process another test is starting.
    private func script(_ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "server.sh")
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private var shell: ShellEnvironment {
        ShellEnvironment(inherited: ["SHELL": "/bin/sh", "HOME": "/", "PATH": "/usr/bin:/bin", "NOCTHLY_LEAK": "leaked"])
    }

    @Test func talksToAProgram() async throws {
        let url = try script(Self.server)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let config = ConnectionConfig(
            name: "sh", transport: .stdio(command: "/bin/sh", arguments: [url.path], environment: ["SECRET": "hunter22"])
        )
        let harness = Harness(opener: .live(shell: shell), attempts: 2)
        try await harness.manager.save(config, secret: nil)
        let state = await harness.wait { $0.status.isConnected || $0.status.failure != nil }
        try #require(state?.status == .connected(toolCount: 2), "\(String(describing: state?.status))")
        let result = try await harness.manager.call(ToolCall(id: "1", name: "sh_env", arguments: [:]))
        // Its own variable and the basics, but nothing of the app's.
        #expect(result.text == "hunter22  /")

        let crashed = try await harness.manager.call(ToolCall(id: "2", name: "sh_crash", arguments: [:]))
        #expect(crashed.isError)
        #expect(await harness.wait { $0.status.isConnected } != nil)
        await harness.manager.stop()
    }

    @Test func explainsAnExit() async throws {
        let url = try script("#!/bin/sh\necho \"cannot start: bad key $SECRET\" >&2\nexit 1\n")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let config = ConnectionConfig(
            name: "sh", transport: .stdio(command: "/bin/sh", arguments: [url.path], environment: ["SECRET": "hunter22"])
        )
        let harness = Harness(opener: .live(shell: shell))
        try await harness.manager.save(config, secret: nil)
        let message = await harness.wait { $0.status.failure != nil }?.status.failure
        #expect(message?.contains("cannot start: bad key •••") == true, "\(message ?? "")")
    }

    @Test func namesACommandThatCannotStart() async throws {
        let url = try script("\u{7F}ELF, but not really")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let config = ConnectionConfig(name: "x", transport: .stdio(command: url.path, arguments: [], environment: [:]))
        let harness = Harness(opener: .live(shell: shell))
        try await harness.manager.save(config, secret: nil)
        let message = await harness.wait { $0.status.failure != nil }?.status.failure
        #expect(message == ConnectionError.launchFailed(url.path).errorDescription)
    }

    @Test func missingCommandsFailAtOnce() async throws {
        let config = ConnectionConfig(name: "x", transport: .stdio(command: "nocthly-no-such-command", arguments: [], environment: [:]))
        let harness = Harness([config], opener: .live(shell: shell))
        await harness.manager.connect(id: config.id)
        #expect(await harness.manager.currentStates()[0].status.failure == ConnectionError.commandNotFound("nocthly-no-such-command").errorDescription)
    }

    @Test func stopEndsAStubbornProgram() async throws {
        let child = try ChildProcess(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"], environment: [:])
        #expect(await !child.waitForExit(atMost: .milliseconds(20)))
        await child.stop(patience: .milliseconds(50))
        #expect(await child.waitForExit(atMost: .zero))
    }

    @Test func readsThePath() async throws {
        #expect(ShellEnvironment.parsePath("hello\nPATH=/old\nHOME=/x\nPATH=/a:/b\n") == "/a:/b")
        #expect(ShellEnvironment.parsePath("nothing") == nil)
        let merged = ShellEnvironment.merged("/a:/usr/bin", home: "/home/x")
        #expect(merged.hasPrefix("/a:/usr/bin:/opt/homebrew/bin:") && merged.contains("/home/x/.local/bin"))
        #expect(merged.split(separator: ":").count { $0 == "/usr/bin" } == 1)
        let variables = await shell.variables(adding: ["PATH": "/mine", "A": "b"])
        #expect(variables["PATH"] == "/mine" && variables["A"] == "b" && variables["NOCTHLY_LEAK"] == nil)
    }

    @Test func findsExecutables() {
        #expect(ShellEnvironment.executable("sh", path: "/nowhere:/bin")?.path == "/bin/sh")
        #expect(ShellEnvironment.executable("/bin/sh", path: "")?.path == "/bin/sh")
        #expect(ShellEnvironment.executable("~/sh", path: "", home: "/bin")?.path == "/bin/sh")
        #expect(ShellEnvironment.executable("./sh", path: "/bin") == nil)
        #expect(ShellEnvironment.executable("/bin", path: "") == nil)
    }

    @Test func theTailHidesSecrets() {
        let tail = TextTail(secrets: ["abcdef", "1"])
        tail.append(Data("first\nkey abcdef 1\n\n".utf8))
        #expect(tail.lastLine == "key ••• 1")
        for _ in 0..<100 { tail.append(Data(String(repeating: "x", count: 1000).utf8)) }
        #expect(tail.text.count == 2048)
    }
}

@Suite struct PipeReaderTests {
    private func reader(_ pipe: Pipe) -> (reader: PipeReader, text: MutexBox<Data>, end: Once) {
        let (text, end) = (MutexBox(Data()), Once())
        return (PipeReader(pipe, onData: { data in text.withLock { $0.append(data) } }, onEnd: { end.happen() }), text, end)
    }

    @Test func readsToTheEnd() async throws {
        let pipe = Pipe()
        let (reader, text, end) = reader(pipe)
        let sent = Data((0..<200_000).map { UInt8($0 % 251) })
        try pipe.fileHandleForWriting.write(contentsOf: sent)
        try pipe.fileHandleForWriting.close()
        #expect(await end.wait(atMost: .seconds(5)))
        #expect(text.withLock { $0 } == sent)
        reader.cancel()
        reader.cancel()
    }

    @Test func endsWhileTheOtherSideIsOpen() async throws {
        let pipe = Pipe()
        let (cancelled, _, end) = reader(pipe)
        cancelled.cancel()
        #expect(await end.wait(atMost: .seconds(5)))

        let other = Pipe()
        var dropped: (reader: PipeReader, text: MutexBox<Data>, end: Once)? = reader(other)
        let ended = try #require(dropped?.end)
        dropped = nil
        #expect(await ended.wait(atMost: .seconds(5)))
    }
}
