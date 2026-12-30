import Foundation
import NocthlyCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A program with its standard streams on pipes. It never outlives `stop()`.
final class ChildProcess: Sendable {
    private let process = Process()
    private let input = Pipe()
    private let exit = Once()
    private let errorText: TextTail
    private let errorReader: PipeReader

    /// What the program writes. Whoever reads it closes it, once nothing watches it any more.
    let output = Pipe()
    /// Where to write what the program reads.
    var inputDescriptor: Int32 { input.fileHandleForWriting.fileDescriptor }
    /// The last line the program wrote to standard error, without the secrets it was given.
    var lastError: String { errorText.lastLine }

    init(executable: URL, arguments: [String], environment: [String: String], secrets: [String] = []) throws {
        let errors = Pipe()
        errorText = TextTail(secrets: secrets)
        errorReader = PipeReader(errors, onData: { [errorText] in errorText.append($0) })
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        process.terminationHandler = { [exit] _ in exit.happen() }
        do {
            try process.run()
        } catch {
            errorReader.cancel()
            throw error
        }
        // The child has its own copies. Ours would hide the end of its output.
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
    }

    func waitForExit(atMost limit: Duration) async -> Bool {
        await exit.wait(atMost: limit)
    }

    /// Closes the program's input, which ends a well-behaved server, then insists. Finish using the descriptors first.
    func stop(patience: Duration = .seconds(1)) async {
        // In its own task: a cancelled caller must not cut the waits short.
        await Task { [self] in
            try? input.fileHandleForWriting.close()
            if await !exit.wait(atMost: patience) {
                send(SIGTERM)
                if await !exit.wait(atMost: patience * 2) {
                    send(SIGKILL)
                    await exit.wait()
                }
            }
            errorReader.cancel()
        }.value
    }

    private func send(_ signal: Int32) {
        let id = process.processIdentifier
        guard process.isRunning, id > 0 else { return }
        // `npx` and shells start the server as their own child. Reach it too when they lead a group.
        _ = kill(getpgid(id) == id ? -id : id, signal)
    }
}

/// The last lines of a stream, with secrets removed.
final class TextTail: Sendable {
    private let limit = 2048
    private let secrets: [String]
    private let data = MutexBox(Data())

    init(secrets: [String]) {
        // Replacing something as short as "1" would only spoil the text.
        self.secrets = secrets.filter { $0.count >= 6 }.sorted { $0.count > $1.count }
    }

    func append(_ new: Data) {
        data.withLock { data in
            data.append(new)
            if data.count > limit * 4 { data = Data(data.suffix(limit * 2)) }
        }
    }

    var text: String {
        var text = String(decoding: data.withLock { $0 }, as: UTF8.self)
        for secret in secrets { text = text.replacingOccurrences(of: secret, with: "•••") }
        return String(text.suffix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The last line that says something.
    var lastLine: String {
        let line = text.split(whereSeparator: \.isNewline).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return String((line ?? "").prefix(200)).trimmingCharacters(in: .whitespaces)
    }
}
