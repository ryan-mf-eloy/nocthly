import Foundation
import NocthlyCore

/// The environment for the programs Nocthly starts: the `PATH` of the person's shell, which an app opened from
/// the Finder does not get, and the few variables programs expect. Nothing else of the app's own leaks.
actor ShellEnvironment {
    static let shared = ShellEnvironment()

    private let inherited: [String: String]
    private var search: Task<String, Never>?

    init(inherited: [String: String] = ProcessInfo.processInfo.environment) {
        self.inherited = inherited
    }

    /// The minimal environment with `added` on top.
    func variables(adding added: [String: String]) async -> [String: String] {
        var variables: [String: String] = [:]
        for name in ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL"] {
            variables[name] = inherited[name]
        }
        variables["HOME"] = variables["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        variables["LANG"] = variables["LANG"] ?? "en_US.UTF-8"
        variables["PATH"] = await path()
        return variables.merging(added) { $1 }
    }

    /// Asks the login shell once, and remembers.
    func path() async -> String {
        if let search { return await search.value }
        let inherited = inherited
        let search = Task { await Self.findPath(inherited) }
        self.search = search
        return await search.value
    }

    private static func findPath(_ inherited: [String: String]) async -> String {
        let shell = inherited["SHELL"].flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil } ?? "/bin/zsh"
        var environment = inherited.filter { ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "PATH"].contains($0.key) }
        environment["TERM"] = "dumb"
        let found = await output(of: shell, arguments: ["-l", "-i", "-c", "/usr/bin/env"], environment: environment)
            .flatMap(parsePath)
        return merged(found ?? inherited["PATH"], home: inherited["HOME"] ?? NSHomeDirectory())
    }

    /// The last `PATH=` line: the shell's own start-up files may print anything before it.
    static func parsePath(_ output: String) -> String? {
        let line = output.split(whereSeparator: \.isNewline).last { $0.hasPrefix("PATH=") }
        return line.map { String($0.dropFirst(5)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Adds the usual homes of `npx`, `uvx` and Homebrew, for a shell that could not answer.
    static func merged(_ path: String?, home: String) -> String {
        var folders = (path ?? "").split(separator: ":").map(String.init)
        for folder in [
            "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ] where !folders.contains(folder) {
            folders.append(folder)
        }
        return folders.joined(separator: ":")
    }

    private static func output(of shell: String, arguments: [String], environment: [String: String]) async -> String? {
        guard let child = try? ChildProcess(
            executable: URL(fileURLWithPath: shell), arguments: arguments, environment: environment
        ) else { return nil }
        let collected = MutexBox(Data())
        let end = Once()
        let reader = PipeReader(
            child.output, onData: { data in collected.withLock { $0.append(data) } }, onEnd: { end.happen() }
        )
        // A start-up file that leaves something running keeps the pipe open, so the end may never come.
        if await child.waitForExit(atMost: .seconds(5)) { _ = await end.wait(atMost: .milliseconds(500)) }
        reader.cancel()
        await child.stop()
        return String(decoding: collected.withLock { $0 }, as: UTF8.self)
    }

    /// Finds `command` the way a shell does.
    static func executable(_ command: String, path: String, home: String = NSHomeDirectory()) -> URL? {
        let command = command == "~" || command.hasPrefix("~/") ? home + command.dropFirst() : command
        let candidates = command.contains("/")
            ? [command] : path.split(separator: ":").map { "\($0)/\(command)" }
        return candidates.first { candidate in
            var isFolder: ObjCBool = false
            return candidate.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: candidate)
                && FileManager.default.fileExists(atPath: candidate, isDirectory: &isFolder) && !isFolder.boolValue
        }.map { URL(fileURLWithPath: $0) }
    }
}
