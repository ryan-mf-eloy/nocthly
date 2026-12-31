import Foundation
import NocthlyCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Another program, for as long as it runs. It does not outlive `stop()`, is always reaped and leaves no pipe open.
/// Nothing here polls: while the program says nothing, no code runs.
final class Program: Sendable {
    enum End: Hashable, Sendable {
        case code(Int32), signal(Int32)
    }

    private struct State: Sendable {
        var end: End?
        /// Pipes that did not reach their end yet.
        var open: Int
        var waiting: [CheckedContinuation<End, Never>] = []
    }

    private let process = Process()
    private let state: MutexBox<State>
    private let readers: [PipeReader]

    /// - Parameters:
    ///   - environment: All of it. Nothing is inherited.
    ///   - output: What it writes, as it comes, and `nil` once at the end.
    ///   - errors: The same for its error output, which is thrown away without it.
    init(
        _ executable: URL, _ arguments: [String], environment: [String: String] = Program.environment,
        output: @escaping @Sendable (Data?) -> Void, errors: (@Sendable (Data?) -> Void)? = nil
    ) throws {
        let listeners = [output] + (errors.map { [$0] } ?? []), pipes = listeners.map { _ in Pipe() }
        let state = MutexBox(State(open: pipes.count))
        self.state = state
        readers = zip(pipes, listeners).map { pipe, listener in
            PipeReader(pipe) { data in
                listener(data)
                if data == nil { Self.settle(state) { $0.open -= 1 } }
            }
        }
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipes[0]
        process.standardError = pipes.count > 1 ? pipes[1] : FileHandle.nullDevice
        process.terminationHandler = { [readers] process in
            let end: End = process.terminationReason == .exit ? .code(process.terminationStatus) : .signal(process.terminationStatus)
            Self.settle(state) { $0.end = end }
            // Something it started may still hold a pipe. What was written before the end is long read by then.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { readers.forEach { $0.cancel() } }
        }
        try process.run()
        // The program has its own copies. Ours would hide the end of what it writes.
        for pipe in pipes { try? pipe.fileHandleForWriting.close() }
    }

    /// Asks it to end, and ends it when it does not. Returns at once.
    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    /// Returns when it is gone and all it wrote was delivered, also when the task is cancelled.
    func end() async -> End {
        await withCheckedContinuation { continuation in
            let end = state.withLock { state -> End? in
                if let end = state.end, state.open == 0 { return end }
                state.waiting.append(continuation)
                return nil
            }
            if let end { continuation.resume(returning: end) }
        }
    }

    private static func settle(_ state: MutexBox<State>, _ change: (inout State) -> Void) {
        let (end, waiting) = state.withLock { state -> (End?, [CheckedContinuation<End, Never>]) in
            change(&state)
            guard let end = state.end, state.open == 0 else { return (nil, []) }
            defer { state.waiting = [] }
            return (end, state.waiting)
        }
        if let end { waiting.forEach { $0.resume(returning: end) } }
    }
}

extension Program {
    /// What a program of the system needs to know. Whatever else is in the environment of the app is none of its business.
    static var environment: [String: String] {
        let kept = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"]
        return ProcessInfo.processInfo.environment.filter { kept.contains($0.key) }.merging(["PATH": "/usr/bin:/bin"]) { $1 }
    }

    struct Answer: Sendable {
        var end: End
        var output = Data()
        var errors = Data()
    }

    /// Runs it once. `nil` when it could not start. Cancelling the task ends the program.
    static func run(
        _ executable: URL, _ arguments: [String], environment: [String: String] = Program.environment, within limit: Duration
    ) async -> Answer? {
        let output = MutexBox(Data()), errors = MutexBox(Data())
        let program = try? Program(
            executable, arguments, environment: environment,
            output: { data in if let data { output.withLock { if $0.count < 40 << 20 { $0.append(data) } } } },
            errors: { data in if let data { errors.withLock { if $0.count < 16 << 10 { $0.append(data) } } } }
        )
        guard let program else { return nil }
        let watch = Task {
            try await Task.sleep(for: limit)
            program.stop()
        }
        defer { watch.cancel() }
        let end = await withTaskCancellationHandler { await program.end() } onCancel: { program.stop() }
        return Answer(end: end, output: output.withLock { $0 }, errors: errors.withLock { $0 })
    }
}
