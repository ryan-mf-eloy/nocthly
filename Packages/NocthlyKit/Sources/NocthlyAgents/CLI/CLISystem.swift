import Foundation
import NocthlyCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The few POSIX calls the command-line backends and the bridge need, with the platform differences in one place.
enum CLISystem {
    struct Failure: Error, Hashable, CustomStringConvertible {
        var operation: String
        var code: Int32
        var description: String { "\(operation): \(String(cString: strerror(code)))" }
    }

    static func failure(_ operation: String, _ code: Int32 = errno) -> Failure {
        Failure(operation: operation, code: code)
    }

    /// Held while descriptors are created and marked close-on-exec, and while a process starts, so a child never
    /// inherits an unrelated pipe and keeps it open.
    static let descriptors = MutexBox(())

    /// A pipe whose ends are not inherited by child processes.
    static func makePipe() throws -> (read: Int32, write: Int32) {
        var ends: [Int32] = [-1, -1]
        try descriptors.withLock { _ in
            guard pipe(&ends) == 0 else { throw failure("pipe") }
            ends.forEach(closeOnExec)
        }
        return (ends[0], ends[1])
    }

    static func closeOnExec(_ descriptor: Int32) {
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    }

    static func setNonBlocking(_ descriptor: Int32, _ on: Bool = true) {
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0 else { return }
        _ = fcntl(descriptor, F_SETFL, on ? flags | O_NONBLOCK : flags & ~O_NONBLOCK)
    }

    /// Makes a write to a closed pipe or socket fail with EPIPE instead of killing the process.
    static func ignoreBrokenPipe(_ descriptor: Int32) {
        #if canImport(Darwin)
        _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        #else
        brokenPipeIgnored
        #endif
    }

    #if !canImport(Darwin)
    // Linux has no per-descriptor option for pipes. Children get the default action back in `spawn`.
    private static let brokenPipeIgnored: Void = { _ = signal(SIGPIPE, SIG_IGN) }()
    #endif

    /// `poll`, repeated when a signal interrupts it. A nil deadline waits forever.
    static func wait(_ descriptors: inout [pollfd], until deadline: ContinuousClock.Instant?) {
        while true {
            var timeout: Int32 = -1
            if let deadline {
                let left = ContinuousClock.now.duration(to: deadline)
                timeout = left <= .zero ? 0 : Int32(min(left / .milliseconds(1) + 1, 1_000_000_000))
            }
            let result = poll(&descriptors, nfds_t(descriptors.count), timeout)
            if result >= 0 || errno != EINTR { return }
        }
    }

    // MARK: - Processes

    struct Spawn {
        var executable: String
        var arguments: [String]
        var environment: [String: String]
        var workingDirectory: String?
        var input: Int32
        var output: Int32
        var errors: Int32
    }

    /// Starts a program in its own session, so it has no terminal and its whole process group can be ended together.
    static func spawn(_ spawn: Spawn) throws -> pid_t {
        #if canImport(Darwin)
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        #else
        var actions = posix_spawn_file_actions_t()
        var attributes = posix_spawnattr_t()
        #endif
        try check(posix_spawn_file_actions_init(&actions), "posix_spawn_file_actions_init")
        defer { posix_spawn_file_actions_destroy(&actions) }
        try check(posix_spawnattr_init(&attributes), "posix_spawnattr_init")
        defer { posix_spawnattr_destroy(&attributes) }

        try check(posix_spawn_file_actions_adddup2(&actions, spawn.input, 0), "adddup2")
        try check(posix_spawn_file_actions_adddup2(&actions, spawn.output, 1), "adddup2")
        try check(posix_spawn_file_actions_adddup2(&actions, spawn.errors, 2), "adddup2")
        if let directory = spawn.workingDirectory {
            #if canImport(Darwin)
            try check(posix_spawn_file_actions_addchdir(&actions, directory), "addchdir")
            #else
            try check(posix_spawn_file_actions_addchdir_np(&actions, directory), "addchdir")
            #endif
        }

        var mask = sigset_t()
        sigemptyset(&mask)
        try check(posix_spawnattr_setsigmask(&attributes, &mask), "setsigmask")
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in [SIGPIPE, SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGCHLD] { sigaddset(&defaults, signal) }
        try check(posix_spawnattr_setsigdefault(&attributes, &defaults), "setsigdefault")
        var flags = Int32(POSIX_SPAWN_SETSIGMASK) | Int32(POSIX_SPAWN_SETSIGDEF)
        #if canImport(Darwin)
        flags |= Int32(POSIX_SPAWN_SETSID) | Int32(POSIX_SPAWN_CLOEXEC_DEFAULT)
        #else
        flags |= 0x80 // POSIX_SPAWN_SETSID, which glibc only declares for GNU sources.
        #endif
        try check(posix_spawnattr_setflags(&attributes, Int16(flags)), "setflags")

        var arguments = ([spawn.executable] + spawn.arguments).map { strdup($0) } + [nil]
        var environment = spawn.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            for pointer in arguments + environment { free(pointer) }
        }
        var pid: pid_t = 0
        let result = descriptors.withLock { _ in
            posix_spawn(&pid, spawn.executable, &actions, &attributes, &arguments, &environment)
        }
        try check(result, "posix_spawn")
        return pid
    }

    private static func check(_ result: Int32, _ operation: String) throws {
        if result != 0 { throw failure(operation, result) }
    }

    /// Blocks until the child has ended, without reaping it: its process id stays reserved until `reap`.
    static func waitForEnd(of pid: pid_t) {
        var info = siginfo_t()
        while waitid(P_PID, id_t(pid), &info, Int32(WEXITED) | Int32(WNOWAIT)) == -1, errno == EINTR {}
    }

    static func reap(_ pid: pid_t) -> ProcessExit {
        var status: Int32 = 0
        var result = waitpid(pid, &status, 0)
        while result == -1, errno == EINTR { result = waitpid(pid, &status, 0) }
        guard result == pid else { return .code(-1) }
        let signal = status & 0x7f
        return signal == 0 ? .code((status >> 8) & 0xff) : .signal(signal)
    }

    // MARK: - Unix sockets

    /// The user on the other end of a connected Unix socket.
    static func peerUser(of descriptor: Int32) -> uid_t? {
        #if canImport(Darwin)
        var user: uid_t = 0
        var group: gid_t = 0
        return getpeereid(descriptor, &user, &group) == 0 ? user : nil
        #else
        // struct ucred { pid_t pid; uid_t uid; gid_t gid; }, which glibc only declares for GNU sources.
        var credentials: [UInt32] = [0, 0, 0]
        var size = socklen_t(MemoryLayout<UInt32>.stride * credentials.count)
        let result = getsockopt(descriptor, SOL_SOCKET, SO_PEERCRED, &credentials, &size)
        return result == 0 ? credentials[1] : nil
        #endif
    }

    static func makeUnixSocket() throws -> Int32 {
        #if canImport(Darwin)
        let kind = SOCK_STREAM
        #else
        let kind = Int32(SOCK_STREAM.rawValue)
        #endif
        let descriptor = try descriptors.withLock { _ in
            let descriptor = socket(AF_UNIX, kind, 0)
            guard descriptor >= 0 else { throw failure("socket") }
            closeOnExec(descriptor)
            return descriptor
        }
        ignoreBrokenPipe(descriptor)
        return descriptor
    }

    /// Longest path a Unix socket address can hold.
    static let socketPathLimit = MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1

    /// Calls `body` with the address of a Unix socket. The path must fit in `socketPathLimit` bytes.
    static func withSocketAddress<Result>(
        _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) -> Result {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: path.utf8.prefix(socketPathLimit))
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, size) }
        }
    }
}

/// How a process ended.
enum ProcessExit: Hashable, Sendable {
    case code(Int32)
    case signal(Int32)

    /// The status a shell would show.
    var status: Int32 {
        switch self {
        case .code(let code): code
        case .signal(let signal): 128 + signal
        }
    }
}
