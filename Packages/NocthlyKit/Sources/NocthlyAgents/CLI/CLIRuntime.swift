import Foundation
import NocthlyCore

/// What the three command-line backends share: where the apps are, the empty folder they run in and the
/// processes that are alive, so the app can end them all when it quits. Make one and share it.
///
/// The apps are the user's own, unmodified and already signed in. Nothing here reads, stores or passes on their
/// credentials.
public final class CLIRuntime: Sendable {
    public let locator: CLILocator
    private let folder: URL
    private let running = MutexBox<[ObjectIdentifier: ProcessChannel]>([:])
    private let folderIsReady = MutexBox(false)

    /// - Parameter folder: Nocthly's own folder for these apps, created when needed. They run in an empty folder
    ///   inside it, always the same one, because their saved sessions belong to a folder.
    public init(folder: URL, locator: CLILocator = CLILocator()) {
        self.folder = folder
        self.locator = locator
    }

    var workspace: URL { folder.appending(path: "workspace", directoryHint: .isDirectory) }
    private var privateFiles: URL { folder.appending(path: "run", directoryHint: .isDirectory) }

    // MARK: - Processes

    /// Starts one of the user's command-line apps in the empty folder, with the minimal environment.
    /// - Parameter files: private files made for this run, deleted when it ends.
    func launch(
        _ executable: URL, _ arguments: [String], environment extra: [String: String] = [:], secrets: [String] = [],
        files: [URL] = []
    ) async throws -> ProcessChannel {
        let environment = await locator.environment().merging(extra) { _, own in own }
        var isRunning = false
        defer { if !isRunning { Self.remove(files) } }
        do {
            try prepareFolder()
            try Task.checkCancellation()
            let channel = try ProcessChannel(ProcessLaunch(
                executable: executable, arguments: arguments, environment: environment,
                workingDirectory: workspace, secrets: secrets
            ))
            isRunning = true
            track(channel, files: files)
            return channel
        } catch let error as CLISystem.Failure {
            throw AgentError.unavailable(L(
                "Não foi possível abrir \(executable.lastPathComponent): \(error)",
                "Could not start \(executable.lastPathComponent): \(error)"
            ))
        }
    }

    private func track(_ channel: ProcessChannel, files: [URL]) {
        let id = ObjectIdentifier(channel)
        running.withLock { $0[id] = channel }
        Task {
            _ = await channel.waitForExit()
            running.withLock { $0[id] = nil }
            Self.remove(files)
        }
    }

    private static func remove(_ files: [URL]) {
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    struct Output: Sendable {
        var exit: ProcessExit
        var text: String
        var errors: String
    }

    /// Runs a short command to its end.
    func run(_ executable: URL, _ arguments: [String], timeout: Duration = .seconds(15)) async throws -> Output {
        let channel = try await launch(executable, arguments)
        defer { channel.stop(.terminate) }
        channel.closeInput()
        return try await withCLITimeout(timeout) {
            var lines: [String] = []
            while let line = try await channel.nextLine() { lines.append(line) }
            try Task.checkCancellation()
            let exit = await channel.waitForExit()
            return Output(exit: exit, text: lines.joined(separator: "\n"), errors: channel.errorTail)
        }
    }

    /// Ends every command-line app that is still running and returns when they are gone. For the app's quit path.
    public func terminateAll() async {
        let channels = running.withLock { Array($0.values) }
        channels.forEach { $0.stop(.terminate) }
        for channel in channels { _ = await channel.waitForExit() }
    }

    /// The same without waiting or asking politely, for when the app has no time left.
    public func killAll() {
        running.withLock { Array($0.values) }.forEach { $0.stop(.kill) }
    }

    // MARK: - Files

    private func prepareFolder() throws {
        try folderIsReady.withLock { isReady in
            let files = FileManager.default
            if !isReady {
                // Left behind by a crash. The tokens in them died with that run.
                try? files.removeItem(at: privateFiles)
            }
            for folder in [folder, workspace, privateFiles] where !files.fileExists(atPath: folder.path) {
                try files.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
            }
            isReady = true
        }
    }

    /// Writes what must not appear on a command line, where every user of the Mac could read it.
    func writePrivateFile(_ content: Data, extension fileExtension: String) throws -> URL {
        try prepareFolder()
        let url = privateFiles.appending(path: "\(UUID().uuidString).\(fileExtension)")
        let created = FileManager.default.createFile(
            atPath: url.path, contents: content, attributes: [.posixPermissions: 0o600]
        )
        guard created else {
            throw AgentError.unavailable(L(
                "Não foi possível gravar na pasta do Nocthly.", "Could not write to Nocthly's folder."
            ))
        }
        return url
    }
}
