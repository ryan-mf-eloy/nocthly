import Foundation
import Testing
import NocthlyCore
@testable import NocthlyAgents
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

private func shell(
    _ script: String, limits: ProcessChannel.Limits = .init(), secrets: [String] = []
) throws -> ProcessChannel {
    try ProcessChannel(ProcessLaunch(
        executable: URL(filePath: "/bin/sh"), arguments: ["-c", script],
        environment: ["PATH": "/usr/bin:/bin:/usr/local/bin"], secrets: secrets
    ), limits: limits)
}

private func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

@Suite("Process channel")
struct CLIProcessTests {
    @Test func echoesLinesBothWays() async throws {
        let channel = try shell("while read line; do echo \"got $line\"; done")
        try await channel.send("one")
        #expect(try await channel.nextLine() == "got one")
        try await channel.send("two")
        #expect(try await channel.nextLine() == "got two")
        channel.closeInput()
        #expect(try await channel.nextLine() == nil)
        #expect(await channel.waitForExit() == .code(0))
    }

    @Test func deliversTheLastLineWithoutANewline() async throws {
        let channel = try shell("printf 'first\\r\\nlast'")
        #expect(try await channel.nextLine() == "first")
        #expect(try await channel.nextLine() == "last")
        #expect(try await channel.nextLine() == nil)
    }

    @Test func reportsStatusSignalAndErrorTail() async throws {
        let failing = try shell("echo 'bad key abc123' >&2; exit 4", secrets: ["abc123"])
        #expect(try await failing.nextLine() == nil)
        #expect(await failing.waitForExit() == .code(4))
        #expect(failing.errorTail == "bad key •••")

        let killed = try shell("kill -9 $$")
        #expect(await killed.waitForExit() == .signal(9))
        #expect(await killed.waitForExit().status == 137)
    }

    @Test func theReasonIsThereAsSoonAsTheProcessIsGone() async throws {
        try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<200 {
                group.addTask {
                    let failing = try shell("echo 'no credit' >&2; exit 1")
                    _ = await failing.waitForExit()
                    return failing.errorTail
                }
            }
            for try await reason in group { #expect(reason == "no credit") }
        }
    }

    @Test func keepsOnlyTheEndOfTheErrorOutput() async throws {
        let channel = try shell(
            "i=0; while [ $i -lt 300 ]; do echo \"line $i\" >&2; i=$((i+1)); done", limits: .init(errorTail: 64)
        )
        _ = try await channel.nextLine()
        _ = await channel.waitForExit()
        #expect(channel.errorTail.hasSuffix("line 299"))
        #expect(channel.errorTail.utf8.count <= 64)
    }

    @Test func missingProgramThrows() {
        #expect(throws: CLISystem.Failure.self) {
            try ProcessChannel(ProcessLaunch(executable: URL(filePath: "/nonexistent/program")))
        }
    }

    @Test func slowReaderHoldsTheProcessBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let done = folder.appending(path: "done")
        // 2 MB of output against room for 64 KB plus the pipe.
        let channel = try shell(
            "yes 0123456789012345678901234567890123456789012345678 | head -n 40000; touch '\(done.path)'",
            limits: .init(unreadBytes: 64 << 10)
        )
        #expect(try await channel.nextLine() != nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!FileManager.default.fileExists(atPath: done.path))
        var count = 1
        while try await channel.nextLine() != nil { count += 1 }
        #expect(count == 40000)
        #expect(await channel.waitForExit() == .code(0))
        #expect(FileManager.default.fileExists(atPath: done.path))
    }

    @Test func sendWaitsForAProcessThatDoesNotRead() async throws {
        let channel = try shell("sleep 60", limits: .init(unsentBytes: 1024))
        let sending = Task { try await channel.send(String(repeating: "x", count: 1 << 20)) }
        try await Task.sleep(for: .milliseconds(50))
        sending.cancel()
        await #expect(throws: CancellationError.self) { try await sending.value }
        channel.stop(.kill)
        _ = await channel.waitForExit()
        await #expect(throws: ProcessChannelError.inputClosed) { try await channel.send("late") }
    }

    @Test func cancelledReaderStopsWaiting() async throws {
        let channel = try shell("sleep 60")
        let reading = Task { try await channel.nextLine() }
        try await Task.sleep(for: .milliseconds(20))
        reading.cancel()
        await #expect(throws: CancellationError.self) { try await reading.value }
        channel.stop(.kill)
        #expect(await channel.waitForExit() == .signal(9))
    }

    @Test func stubbornProcessAndItsChildrenAreKilled() async throws {
        // Its patience never ends here, however long a busy machine takes: only the last stop kills.
        let channel = try shell(
            "trap '' TERM INT; sleep 60 & echo $!; while true; do sleep 60; done", limits: .init(finishing: .seconds(60), grace: .seconds(60))
        )
        let line = try await channel.nextLine()
        let child = try #require(line.flatMap { pid_t($0) })
        #expect(isAlive(child))
        channel.stop(.terminate)
        #expect(try await channel.nextLine() == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(isAlive(channel.processID))
        channel.stop(.kill)
        #expect(await channel.waitForExit() == .signal(9))
        #expect(!isAlive(channel.processID), "reaped, not a zombie")
        #expect(try await eventually { !isAlive(child) || isZombie(child) })
    }

    @Test(arguments: [ProcessChannel.StopPlan.finish, .interrupt, .terminate])
    func everyPlanEndsInAKill(plan: ProcessChannel.StopPlan) async throws {
        let channel = try shell(
            "trap '' TERM INT; echo ready; while true; do sleep 60; done",
            limits: .init(finishing: .milliseconds(20), grace: .milliseconds(20))
        )
        #expect(try await channel.nextLine() == "ready")
        channel.stop(plan)
        #expect(await channel.exit(within: .seconds(10)) == .signal(SIGKILL))
    }

    @Test func aFinishedProcessMayEndByItself() async throws {
        let channel = try shell("cat; exit 3")
        channel.stop(.finish)
        #expect(await channel.waitForExit() == .code(3))
    }

    @Test func leftoversOfAFinishedProcessAreEnded() async throws {
        // The background child keeps the output open after its parent has gone.
        let channel = try shell("sleep 60 & echo $!")
        let line = try await channel.nextLine()
        let child = try #require(line.flatMap { pid_t($0) })
        #expect(try await channel.nextLine() == nil)
        #expect(await channel.waitForExit() == .code(0))
        #expect(try await eventually { !isAlive(child) || isZombie(child) })
    }

    @Test func exitWithinALimit() async throws {
        let channel = try shell("sleep 60")
        #expect(await channel.exit(within: .milliseconds(20)) == nil)
        channel.stop(.kill)
        #expect(await channel.exit(within: .seconds(10)) == .signal(9))
    }

    /// The container has no init to reap orphans, so a killed grandchild may stay as a zombie there.
    private func isZombie(_ pid: pid_t) -> Bool {
        guard let status = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8) else { return false }
        return status.split(separator: ")").last?.hasPrefix(" Z") ?? false
    }
}

@Suite("Line splitting")
struct CLILineSplitterTests {
    @Test func joinsPiecesAndSkipsBlankLines() {
        var splitter = CLILineSplitter()
        #expect(splitter.append(Array("{\"a\"".utf8)[...]).isEmpty)
        #expect(splitter.append(Array(":1}\n\n\r\nnext\r\npar".utf8)[...]) == ["{\"a\":1}", "next"])
        #expect(splitter.finish() == "par")
        #expect(splitter.finish() == nil)
    }

    @Test func keepsCharactersSplitAcrossPieces() {
        var splitter = CLILineSplitter()
        let bytes = Array("reunião\n".utf8)
        _ = splitter.append(bytes[..<6])
        #expect(splitter.append(bytes[6...]) == ["reunião"])
    }

    @Test func dropsALineThatIsTooLong() {
        var splitter = CLILineSplitter(limit: 4)
        #expect(splitter.append(Array("12345".utf8)[...]).isEmpty)
        #expect(splitter.append(Array("67\nok\n".utf8)[...]) == ["ok"])
    }
}

@Suite("Finding command-line apps")
struct CLILocatorTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString)")

    private func write(_ path: String, _ content: String) throws -> URL {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeExecutable(content, to: url)
        return url
    }

    /// A login shell that prints noise and sets PATH and a key, the way a .zshrc does.
    private func loginShell(folder: String, script: String = "") throws -> URL {
        try write("shell", """
            #!/bin/sh
            echo run >> '\(root.path)/runs'
            echo 'Welcome back!'
            \(script)
            export PATH='\(folder)':/usr/bin:/bin CODEX_HOME='/tmp/codex home' OPENAI_API_KEY=sk-secret
            while [ "$1" != "-c" ]; do shift; done
            exec /bin/sh -c "$2"
            """)
    }

    private var shellRuns: Int {
        (try? String(contentsOf: root.appending(path: "runs"), encoding: .utf8))?.split(separator: "\n").count ?? 0
    }

    @Test func usesTheLoginShellPathOnce() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let tool = try write("from shell/codex", "#!/bin/sh\n")
        _ = try write("known/codex", "#!/bin/sh\n")
        let locator = CLILocator(configuration: .init(
            shell: try loginShell(folder: root.appending(path: "from shell").path),
            environment: ["HOME": root.path, "ANTHROPIC_API_KEY": "sk-secret", "PATH": "/usr/bin:/bin"],
            knownFolders: [root.appending(path: "known")]
        ))
        async let first = locator.locate("codex")
        async let second = locator.locate("codex")
        #expect(await first?.path == tool.path)
        #expect(await second?.path == tool.path)
        #expect(shellRuns == 1)

        let environment = await locator.environment()
        #expect(environment["CODEX_HOME"] == "/tmp/codex home")
        #expect(environment["HOME"] == root.path)
        #expect(environment.values.allSatisfy { !$0.contains("sk-secret") })
        #expect(environment["PATH"]?.hasPrefix(root.appending(path: "from shell").path) == true)
        #expect(environment["PATH"]?.contains(root.appending(path: "known").path) == true)
        #expect(shellRuns == 1)
    }

    @Test func fallsBackToKnownFoldersWhenTheShellHangs() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let tool = try write("known/claude", "#!/bin/sh\n")
        try "not executable".write(to: root.appending(path: "known/notes.txt"), atomically: true, encoding: .utf8)
        let locator = CLILocator(configuration: .init(
            shell: try loginShell(folder: "/usr/bin", script: "sleep 60"), environment: [:],
            knownFolders: [root.appending(path: "known")], shellTimeout: .milliseconds(60)
        ))
        #expect(await locator.locate("claude")?.path == tool.path)
        #expect(await locator.locate("notes.txt") == nil)
        #expect(await locator.locate("known") == nil)
    }

    @Test func findsAnAppInstalledLater() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = CLILocator(configuration: .init(
            shell: try loginShell(folder: root.appending(path: "new").path), environment: [:], knownFolders: [],
            retryInterval: .zero
        ))
        #expect(await locator.locate("agy") == nil)
        let tool = try write("new/agy", "#!/bin/sh\n")
        #expect(await locator.locate("agy")?.path == tool.path)
    }

    @Test func readsOnlyTheVariablesItAskedFor() {
        var report = ShellReport()
        for line in [
            "noise", "\u{1b}]133;A__NOCTHLY__PATH", "/a:/b", "late noise", "__NOCTHLY__LANG", "__NOCTHLY__SECRET", "x",
            "__NOCTHLY__END",
        ] { report.read(line) }
        #expect(report.variables == ["PATH": "/a:/b"])
        #expect(report.isComplete)
        #expect(!ShellReport.command.contains("API_KEY"))
    }
}
