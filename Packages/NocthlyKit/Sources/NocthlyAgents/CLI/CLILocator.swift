import Foundation
import NocthlyCore

/// Finds the user's command-line apps and the environment to run them in.
///
/// It looks along the `PATH` of the user's login shell, then in the folders where installers usually put them.
/// The shell runs at most once, and again only when something is missing, in case it was just installed.
public actor CLILocator {
    public struct Configuration: Sendable {
        /// The user's login shell. Nil skips it.
        public var shell: URL?
        /// This process's environment. Only a short allow-list of it is ever used.
        public var environment: [String: String]
        /// Searched after the login shell's `PATH`.
        public var knownFolders: [URL]
        public var shellTimeout: Duration
        /// How long a failed search is trusted before asking the shell again.
        public var retryInterval: Duration

        public init(
            shell: URL?, environment: [String: String], knownFolders: [URL],
            shellTimeout: Duration = .seconds(6), retryInterval: Duration = .seconds(20)
        ) {
            self.shell = shell
            self.environment = environment
            self.knownFolders = knownFolders
            self.shellTimeout = shellTimeout
            self.retryInterval = retryInterval
        }

        public static var current: Configuration {
            let environment = ProcessInfo.processInfo.environment
            let home = FileManager.default.homeDirectoryForCurrentUser
            let shell = environment["SHELL"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? "/bin/zsh"
            return Configuration(
                shell: URL(filePath: shell), environment: environment,
                knownFolders: [
                    home.appending(path: ".local/bin"),
                    URL(filePath: "/opt/homebrew/bin"),
                    URL(filePath: "/usr/local/bin"),
                ]
            )
        }
    }

    private struct ShellResult: Sendable {
        var variables: [String: String]
        var readAt: ContinuousClock.Instant
    }

    private let configuration: Configuration
    private var shell: Task<ShellResult, Never>?

    public init(configuration: Configuration = .current) { self.configuration = configuration }

    /// The executable called `name`, or nil when it is not installed.
    public func locate(_ name: String) async -> URL? {
        let shell = await shellResult()
        if let found = search(name, in: shell) { return found }
        guard shell.readAt.duration(to: .now) > configuration.retryInterval else { return nil }
        refresh()
        return search(name, in: await shellResult())
    }

    /// The minimal environment for a command-line app: no API keys, and the login shell's `PATH`.
    public func environment() async -> [String: String] {
        let shell = await shellResult()
        var environment = CLIEnvironment.filtered(configuration.environment)
        environment.merge(shell.variables) { _, fromShell in fromShell }
        environment["PATH"] = CLIEnvironment.searchPath(
            environment["PATH"],
            adding: configuration.knownFolders.map(\.path) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        )
        if environment["HOME"] == nil { environment["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path }
        if environment["USER"] == nil { environment["USER"] = NSUserName() }
        environment["TERM"] = "dumb"
        environment["NO_COLOR"] = "1"
        return environment
    }

    /// Forgets what the login shell said, so the next search asks it again.
    public func refresh() { shell = nil }

    private func search(_ name: String, in shell: ShellResult) -> URL? {
        let path = CLIEnvironment.searchPath(
            shell.variables["PATH"] ?? configuration.environment["PATH"], adding: configuration.knownFolders.map(\.path)
        )
        return path.split(separator: ":").lazy
            .map { URL(filePath: String($0)).appending(path: name) }
            .first(where: Self.isExecutable)
    }

    private static func isExecutable(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && !isFolder.boolValue
            && FileManager.default.isExecutableFile(atPath: url.path)
    }

    // MARK: - Login shell

    private func shellResult() async -> ShellResult {
        if let shell { return await shell.value }
        let configuration = configuration
        let task = Task { ShellResult(variables: await Self.readShell(configuration), readAt: .now) }
        shell = task
        return await task.value
    }

    private static func readShell(_ configuration: Configuration) async -> [String: String] {
        guard let shell = configuration.shell, isExecutable(shell) else { return [:] }
        // Interactive first: many people set PATH in .zshrc, which a plain login shell does not read.
        for flags in [["-l", "-i", "-c"], ["-l", "-c"]] {
            let found = await readShell(shell, flags: flags, configuration)
            if found["PATH"] != nil { return found }
        }
        return [:]
    }

    private static func readShell(
        _ shell: URL, flags: [String], _ configuration: Configuration
    ) async -> [String: String] {
        var environment = CLIEnvironment.filtered(configuration.environment)
        environment["PATH"] = CLIEnvironment.searchPath(
            environment["PATH"], adding: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        )
        environment["TERM"] = "dumb"
        environment["DISABLE_AUTO_UPDATE"] = "true" // Oh My Zsh would stop to ask about updating.
        let launch = ProcessLaunch(
            executable: shell, arguments: flags + [ShellReport.command], environment: environment,
            workingDirectory: URL(filePath: "/")
        )
        guard let channel = try? ProcessChannel(launch) else { return [:] }
        channel.closeInput()
        let report = try? await withCLITimeout(configuration.shellTimeout) {
            var report = ShellReport()
            while !report.isComplete, let line = try await channel.nextLine() { report.read(line) }
            return report
        }
        // Interactive shells ignore a polite request to end.
        channel.stop(.kill)
        return report?.variables ?? [:]
    }
}

/// Asks a shell for named variables only, in words zsh, bash and fish share, and reads the answer past whatever
/// the user's start-up files print.
struct ShellReport: Sendable {
    private static let marker = "__NOCTHLY__"
    private static let end = "END"

    static var command: String {
        let questions = CLIEnvironment.shellVariables.map { "echo '\(marker)\($0)'; /usr/bin/printenv \($0)" }
        return (questions + ["echo '\(marker)\(end)'"]).joined(separator: "; ")
    }

    private(set) var variables: [String: String] = [:]
    private(set) var isComplete = false
    private var current: String?

    mutating func read(_ line: String) {
        if let range = line.range(of: Self.marker, options: .backwards) {
            let name = String(line[range.upperBound...])
            isComplete = name == Self.end
            current = CLIEnvironment.shellVariables.contains(name) ? name : nil
        } else if let current, variables[current] == nil {
            variables[current] = line
            self.current = nil
        }
    }
}
