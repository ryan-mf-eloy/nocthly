import Foundation
import NocthlyCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct ProcessLaunch: Sendable {
    var executable: URL
    var arguments: [String] = []
    /// The whole environment of the process. Nothing is inherited.
    var environment: [String: String] = [:]
    var workingDirectory: URL?
    /// Values that must never show up in an error message, such as the bridge token.
    var secrets: [String] = []
}

enum ProcessChannelError: Error, Hashable {
    /// The process closed its input or ended.
    case inputClosed
}

/// A running command-line program, spoken to in lines.
///
/// One thread moves the bytes and one waits for the process to end. Both end with it, so nothing runs when idle.
/// The process never outlives a `stop`: it is signalled, killed after a grace period and always reaped.
final class ProcessChannel: Sendable {
    /// A series of ever firmer requests to end.
    enum StopPlan: Sendable {
        /// Close its input, then terminate, then kill. For a program that has nothing left to do.
        case finish
        /// Ctrl-C first, so the program can save its session.
        case interrupt
        case terminate
        case kill

        fileprivate func steps(_ limits: Limits) -> [(after: Duration, signal: Int32?)] {
            switch self {
            case .finish: [(.zero, nil), (limits.finishing, SIGTERM), (limits.grace, SIGKILL)]
            case .interrupt: [(.zero, SIGINT), (limits.grace, SIGTERM), (limits.grace, SIGKILL)]
            case .terminate: [(.zero, SIGTERM), (limits.grace, SIGKILL)]
            case .kill: [(.zero, SIGKILL)]
            }
        }
    }

    struct Limits: Sendable {
        /// Output waiting to be read. Above this the process is left to block on its own pipe.
        var unreadBytes = 4 << 20
        /// Input waiting to be written. Above this `send` waits.
        var unsentBytes = 1 << 20
        var errorTail = 8 << 10
        /// How long to wait for the last output after the process ended, when a descendant keeps the pipe open.
        var linger: Duration = .milliseconds(250)
        /// How long a process may take to end by itself once its input is closed.
        var finishing: Duration = .seconds(5)
        /// How long it may take after each signal before the next, firmer one.
        var grace: Duration = .seconds(2)
    }

    private typealias LineContinuation = CheckedContinuation<String?, any Error>

    private struct State: Sendable {
        var lines: ArraySlice<String> = []
        var unreadBytes = 0
        var readingPaused = false
        var outputEnded = false
        var discardsOutput = false
        var lineWaiters: [(id: UInt64, continuation: LineContinuation)] = []

        var outgoing: ArraySlice<[UInt8]> = []
        var unsentBytes = 0
        var closeInputWhenSent = false
        var inputClosed = false
        var sendWaiters: [(id: UInt64, continuation: CheckedContinuation<Void, any Error>)] = []

        var errorTail: [UInt8] = []

        var exit: ProcessExit?
        /// Set once what the process wrote to its error output before it ended was read too.
        var announcedExit: ProcessExit?
        var exitWaiters: [(id: UInt64, continuation: CheckedContinuation<ProcessExit?, Never>)] = []
        var stopSteps: ArraySlice<(after: Duration, signal: Int32?)> = []
        var nextStep: ContinuousClock.Instant?
        var stopping = false

        var wake: Int32?
        var nextID: UInt64 = 0

        mutating func newID() -> UInt64 {
            nextID += 1
            return nextID
        }
    }

    let processID: pid_t
    private let state = MutexBox(State())
    private let limits: Limits
    private let secrets: [String]

    init(_ launch: ProcessLaunch, limits: Limits = Limits()) throws {
        self.limits = limits
        // Anything shorter is no secret, and hiding it would garble the message.
        secrets = launch.secrets.filter { $0.count >= 6 }

        var opened: [Int32] = []
        func newPipe() throws -> (read: Int32, write: Int32) {
            let ends = try CLISystem.makePipe()
            opened += [ends.read, ends.write]
            return ends
        }
        let input: (read: Int32, write: Int32), output: (read: Int32, write: Int32)
        let errors: (read: Int32, write: Int32), wake: (read: Int32, write: Int32)
        do {
            input = try newPipe()
            output = try newPipe()
            errors = try newPipe()
            wake = try newPipe()
            processID = try CLISystem.spawn(.init(
                executable: launch.executable.path, arguments: launch.arguments, environment: launch.environment,
                workingDirectory: launch.workingDirectory?.path,
                input: input.read, output: output.write, errors: errors.write
            ))
        } catch {
            opened.forEach { close($0) }
            throw error
        }
        for descriptor in [input.read, output.write, errors.write] { close(descriptor) }
        for descriptor in [input.write, output.read, errors.read, wake.read, wake.write] {
            CLISystem.setNonBlocking(descriptor)
        }
        CLISystem.ignoreBrokenPipe(input.write)
        state.withLock { $0.wake = wake.write }

        Self.startThread("cli-io") { [self] in
            moveBytes(input: input.write, output: output.read, errors: errors.read, wake: wake.read)
        }
        Self.startThread("cli-wait") { [self] in waitForEnd() }
    }

    private static func startThread(_ name: String, _ body: @escaping @Sendable () -> Void) {
        let thread = Thread(block: body)
        thread.name = "nocthly.\(name)"
        thread.start()
    }

    // MARK: - Reading

    /// The next line of output, or nil once the process has closed it. One reader at a time.
    func nextLine() async throws -> String? {
        let id = state.withLock { $0.newID() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: LineContinuation) in
                let ready: Result<String?, any Error>? = state.withLock { state in
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if let line = state.lines.popFirst() {
                        state.unreadBytes -= line.utf8.count
                        if state.readingPaused, state.unreadBytes <= limits.unreadBytes / 2 {
                            state.readingPaused = false
                            wake(&state)
                        }
                        return .success(line)
                    }
                    if state.outputEnded { return .success(nil) }
                    state.lineWaiters.append((id, continuation))
                    return nil
                }
                if let ready { continuation.resume(with: ready) }
            }
        } onCancel: {
            let waiter = state.withLock { state -> LineContinuation? in
                guard let index = state.lineWaiters.firstIndex(where: { $0.id == id }) else { return nil }
                return state.lineWaiters.remove(at: index).continuation
            }
            waiter?.resume(throwing: CancellationError())
        }
    }

    /// The end of what the process wrote to its error output, without the launch's secrets.
    var errorTail: String {
        let bytes = state.withLock { $0.errorTail }
        return redact(String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func redact(_ text: String) -> String {
        secrets.reduce(text) { $0.replacing($1, with: "•••") }
    }

    // MARK: - Writing

    /// Queues one line, and waits while the process is not reading what it was already sent.
    func send(_ line: String) async throws {
        var bytes = Array(line.utf8)
        bytes.append(0x0A)
        let id = try state.withLock { state in
            guard !state.inputClosed, !state.closeInputWhenSent else { throw ProcessChannelError.inputClosed }
            state.outgoing.append(bytes)
            state.unsentBytes += bytes.count
            wake(&state)
            return state.newID()
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let ready: Result<Void, any Error>? = state.withLock { state in
                    if state.unsentBytes <= limits.unsentBytes { return .success(()) }
                    if state.inputClosed { return .failure(ProcessChannelError.inputClosed) }
                    if Task.isCancelled { return .failure(CancellationError()) }
                    state.sendWaiters.append((id, continuation))
                    return nil
                }
                if let ready { continuation.resume(with: ready) }
            }
        } onCancel: {
            let waiter = state.withLock { state -> CheckedContinuation<Void, any Error>? in
                guard let index = state.sendWaiters.firstIndex(where: { $0.id == id }) else { return nil }
                return state.sendWaiters.remove(at: index).continuation
            }
            waiter?.resume(throwing: CancellationError())
        }
    }

    /// Closes the process's input after what is queued has been written.
    func closeInput() {
        state.withLock { state in
            state.closeInputWhenSent = true
            wake(&state)
        }
    }

    // MARK: - Ending

    /// Ends the process. Returns at once; use `waitForExit` to know when it is gone. Unread output is dropped.
    func stop(_ plan: StopPlan) {
        let waiters = state.withLock { state -> [LineContinuation] in
            if case .kill = plan { state.stopping = false }
            guard !state.stopping else { return [] }
            state.stopping = true
            state.discardsOutput = true
            state.outputEnded = true
            state.lines = []
            state.unreadBytes = 0
            state.readingPaused = false
            state.closeInputWhenSent = true
            if state.exit == nil {
                state.stopSteps = plan.steps(limits)[...]
                state.nextStep = .now
                takeDueSteps(&state)
            }
            wake(&state)
            defer { state.lineWaiters = [] }
            return state.lineWaiters.map(\.continuation)
        }
        waiters.forEach { $0.resume(returning: nil) }
    }

    /// Returns when the process is gone, even if the task is cancelled: only use it after `stop` or on a process
    /// that ends by itself.
    func waitForExit() async -> ProcessExit {
        let exit = await withCheckedContinuation { continuation in
            addExitWaiter(state.withLock { $0.newID() }, continuation, cancellable: false)
        }
        return exit ?? .code(-1)
    }

    /// How the process ended, or nil when it is still running after `limit` or the task is cancelled.
    func exit(within limit: Duration) async -> ProcessExit? {
        let id = state.withLock { $0.newID() }
        let timer = Task {
            try? await Task.sleep(for: limit)
            giveUpWaiting(id: id)
        }
        defer { timer.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { addExitWaiter(id, $0, cancellable: true) }
        } onCancel: {
            timer.cancel()
        }
    }

    private func addExitWaiter(
        _ id: UInt64, _ continuation: CheckedContinuation<ProcessExit?, Never>, cancellable: Bool
    ) {
        let (waits, exit) = state.withLock { state -> (Bool, ProcessExit?) in
            guard state.announcedExit == nil, !(cancellable && Task.isCancelled) else { return (false, state.announcedExit) }
            state.exitWaiters.append((id, continuation))
            return (true, nil)
        }
        if !waits { continuation.resume(returning: exit) }
    }

    private func giveUpWaiting(id: UInt64) {
        let waiter = state.withLock { state -> CheckedContinuation<ProcessExit?, Never>? in
            guard let index = state.exitWaiters.firstIndex(where: { $0.id == id }) else { return nil }
            return state.exitWaiters.remove(at: index).continuation
        }
        waiter?.resume(returning: nil)
    }

    /// Signals are only sent here, under the lock and before the process is reaped, so its id cannot have been reused.
    private func takeDueSteps(_ state: inout State) {
        guard state.exit == nil else { return }
        while let due = state.nextStep, due <= .now, let step = state.stopSteps.popFirst() {
            switch step.signal {
            case SIGKILL?: kill(-processID, SIGKILL)
            case let signal?: kill(processID, signal)
            case nil: break
            }
            state.nextStep = state.stopSteps.first.map { .now + $0.after }
        }
    }

    private func waitForEnd() {
        CLISystem.waitForEnd(of: processID)
        state.withLock { state in
            // Whatever the program left running in its session, such as tool servers, ends with it.
            kill(-processID, SIGKILL)
            state.exit = CLISystem.reap(processID)
            state.nextStep = nil
            state.stopSteps = []
            wake(&state)
        }
    }

    /// Only the thread that moves the bytes knows when the reason the process gave has been read.
    private func announceExit() {
        let (exit, waiters) = state.withLock { state -> (ProcessExit?, [CheckedContinuation<ProcessExit?, Never>]) in
            state.announcedExit = state.exit
            defer { state.exitWaiters = [] }
            return (state.exit, state.exitWaiters.map(\.continuation))
        }
        waiters.forEach { $0.resume(returning: exit) }
    }

    // MARK: - Moving bytes

    private func wake(_ state: inout State) {
        guard let descriptor = state.wake else { return }
        var byte: UInt8 = 1
        _ = write(descriptor, &byte, 1)
    }

    private struct Turn: Sendable {
        var hasExited: Bool
        var reads: Bool
        var chunk: [UInt8]?
        var closesInput: Bool
        var deadline: ContinuousClock.Instant?
    }

    private func moveBytes(input: Int32, output: Int32, errors: Int32, wake: Int32) {
        var input: Int32? = input, output: Int32? = output, errors: Int32? = errors
        var splitter = CLILineSplitter()
        var buffer = [UInt8](repeating: 0, count: 64 << 10)
        var sent = 0
        var giveUp: ContinuousClock.Instant?
        var isAnnounced = false

        while true {
            let turn = state.withLock { state -> Turn in
                takeDueSteps(&state)
                return Turn(
                    hasExited: state.exit != nil, reads: !state.readingPaused, chunk: state.outgoing.first,
                    closesInput: state.outgoing.isEmpty && state.closeInputWhenSent, deadline: state.nextStep
                )
            }
            if let descriptor = input, turn.closesInput || turn.hasExited {
                close(descriptor)
                input = nil
                inputDidClose()
            }
            if turn.hasExited {
                if !isAnnounced {
                    // All it wrote is already in the pipe. A few reads empty it, and a descendant that goes on writing
                    // to it cannot hold the news back.
                    for _ in 0..<8 {
                        guard let descriptor = errors, case .bytes(let count) = readAvailable(descriptor, &buffer) else { break }
                        keepErrors(buffer[..<count])
                    }
                    announceExit()
                    isAnnounced = true
                }
                if output == nil, errors == nil { break }
                if turn.reads {
                    let limit = giveUp ?? .now + limits.linger
                    if limit <= .now { break }
                    giveUp = limit
                }
            }

            var descriptors = [pollfd(fd: wake, events: Int16(POLLIN), revents: 0)]
            if let input {
                descriptors.append(pollfd(fd: input, events: turn.chunk == nil ? 0 : Int16(POLLOUT), revents: 0))
            }
            if let output, turn.reads { descriptors.append(pollfd(fd: output, events: Int16(POLLIN), revents: 0)) }
            if let errors { descriptors.append(pollfd(fd: errors, events: Int16(POLLIN), revents: 0)) }
            CLISystem.wait(&descriptors, until: turn.hasExited && turn.reads ? giveUp : turn.deadline)

            for descriptor in descriptors where descriptor.revents != 0 {
                switch descriptor.fd {
                case wake:
                    while read(wake, &buffer, buffer.count) > 0 {}
                case output:
                    switch readAvailable(descriptor.fd, &buffer) {
                    case .bytes(let count):
                        if giveUp != nil { giveUp = .now + limits.linger }
                        deliver(splitter.append(buffer[..<count]))
                    case .nothing: break
                    case .ended:
                        close(descriptor.fd)
                        output = nil
                        deliver(splitter.finish().map { [$0] } ?? [])
                        outputDidEnd()
                    }
                case errors:
                    switch readAvailable(descriptor.fd, &buffer) {
                    case .bytes(let count): keepErrors(buffer[..<count])
                    case .nothing: break
                    case .ended:
                        close(descriptor.fd)
                        errors = nil
                    }
                case input:
                    let isBroken = descriptor.revents & Int16(POLLERR | POLLHUP | POLLNVAL) != 0
                    if !isBroken, let chunk = turn.chunk {
                        let count = chunk.withUnsafeBytes { bytes in
                            write(descriptor.fd, bytes.baseAddress.map { $0 + sent }, bytes.count - sent)
                        }
                        if count >= 0 {
                            sent += count
                            if sent == chunk.count {
                                sent = 0
                                chunkDidLeave()
                            }
                            continue
                        }
                        if errno == EAGAIN || errno == EINTR { continue }
                    } else if !isBroken {
                        continue
                    }
                    close(descriptor.fd)
                    input = nil
                    inputDidClose()
                default: break
                }
            }
        }

        if output != nil { deliver(splitter.finish().map { [$0] } ?? []) }
        for descriptor in [input, output, errors].compactMap(\.self) { close(descriptor) }
        inputDidClose()
        outputDidEnd()
        state.withLock { state in
            if let descriptor = state.wake { close(descriptor) }
            state.wake = nil
        }
        close(wake)
    }

    private enum ReadResult { case bytes(Int), nothing, ended }

    private func readAvailable(_ descriptor: Int32, _ buffer: inout [UInt8]) -> ReadResult {
        let count = read(descriptor, &buffer, buffer.count)
        if count > 0 { return .bytes(count) }
        if count < 0, errno == EAGAIN || errno == EINTR { return .nothing }
        return .ended
    }

    private func deliver(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        let ready = state.withLock { state -> [(LineContinuation, String)] in
            guard !state.discardsOutput else { return [] }
            state.lines.append(contentsOf: lines)
            state.unreadBytes += lines.reduce(0) { $0 + $1.utf8.count }
            var ready: [(LineContinuation, String)] = []
            while !state.lineWaiters.isEmpty, let line = state.lines.popFirst() {
                state.unreadBytes -= line.utf8.count
                ready.append((state.lineWaiters.removeFirst().continuation, line))
            }
            state.readingPaused = state.unreadBytes > limits.unreadBytes
            return ready
        }
        for (waiter, line) in ready { waiter.resume(returning: line) }
    }

    private func outputDidEnd() {
        let waiters = state.withLock { state -> [LineContinuation] in
            state.outputEnded = true
            defer { state.lineWaiters = [] }
            return state.lineWaiters.map(\.continuation)
        }
        waiters.forEach { $0.resume(returning: nil) }
    }

    private func chunkDidLeave() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            if let chunk = state.outgoing.popFirst() { state.unsentBytes -= chunk.count }
            guard state.unsentBytes <= limits.unsentBytes else { return [] }
            defer { state.sendWaiters = [] }
            return state.sendWaiters.map(\.continuation)
        }
        waiters.forEach { $0.resume() }
    }

    private func inputDidClose() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            state.inputClosed = true
            state.outgoing = []
            state.unsentBytes = 0
            defer { state.sendWaiters = [] }
            return state.sendWaiters.map(\.continuation)
        }
        waiters.forEach { $0.resume(throwing: ProcessChannelError.inputClosed) }
    }

    private func keepErrors(_ bytes: ArraySlice<UInt8>) {
        state.withLock { state in
            state.errorTail.append(contentsOf: bytes)
            if state.errorTail.count > limits.errorTail {
                state.errorTail.removeFirst(state.errorTail.count - limits.errorTail)
            }
        }
    }
}
