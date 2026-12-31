import Dispatch
import Foundation

/// File work in a folder of the person, which may belong to a cloud drive: slow, refusing or not there at all.
public enum FolderAccess {
    public enum Problem: Error, Hashable, Sendable {
        /// The folder, or the drive it belongs to, is not on this Mac now.
        case missing(path: String)
        /// The drive did not answer in time.
        case notResponding(path: String)
    }

    /// Long enough for the person to answer the question macOS asks the first time an app looks inside a drive.
    public static let questionLimit: Duration = .seconds(40)

    // MARK: Time limit

    private static let clock = DispatchQueue(label: "app.nocthly.folders", qos: .utility)
    /// Folders with work that never came back. Each keeps a thread, so nobody else waits there until it does.
    private static let stuck = MutexBox<Set<String>>([])

    /// Runs file work outside Swift's threads and stops waiting for it after `limit`. What was started goes on, since
    /// nothing can interrupt a system call.
    public static func run<Value: Sendable>(
        in folder: URL, within limit: Duration = .seconds(10), _ work: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            start(in: folder, limit: limit, work) { continuation.resume(with: $0) }
        }
    }

    /// The same for code that is not asynchronous. Never on the main thread.
    public static func wait<Value: Sendable>(
        in folder: URL, within limit: Duration = .seconds(5), _ work: @escaping @Sendable () throws -> Value
    ) throws -> Value {
        let result = MutexBox<Result<Value, any Error>?>(nil), done = DispatchSemaphore(value: 0)
        start(in: folder, limit: limit, work) { value in
            result.withLock { $0 = value }
            done.signal()
        }
        // With a limit of its own: the clock of `start` needs a thread of the system's pool, and there may be none to spare.
        _ = done.wait(timeout: .now() + .milliseconds(Int(limit / .milliseconds(1)) + 250))
        guard let result = result.withLock({ $0 }) else { throw Problem.notResponding(path: folder.path) }
        return try result.get()
    }

    /// Calls `finish` exactly once.
    private static func start<Value: Sendable>(
        in folder: URL, limit: Duration, _ work: @escaping @Sendable () throws -> Value,
        finish: @escaping @Sendable (Result<Value, any Error>) -> Void
    ) {
        let path = folder.standardizedFileURL.path
        guard !stuck.withLock({ $0.contains(path) }) else { return finish(.failure(Problem.notResponding(path: path))) }
        // Whoever comes first answers. The other one only keeps the list right, in the same step.
        let isOver = MutexBox(false)
        // A thread of its own. The queues of the system share a few, and when all of them are waiting for this work, as in
        // `wait`, it would never begin.
        Thread.detachNewThread {
            let result = Result { try work() }
            let isLate = isOver.withLock { over in
                if over { stuck.withLock { _ = $0.remove(path) } }
                defer { over = true }
                return over
            }
            if !isLate { finish(result) }
        }
        clock.asyncAfter(deadline: .now() + .milliseconds(Int(limit / .milliseconds(1)))) {
            let isDone = isOver.withLock { over in
                if !over { stuck.withLock { _ = $0.insert(path) } }
                defer { over = true }
                return over
            }
            if !isDone { finish(.failure(Problem.notResponding(path: path))) }
        }
    }

    // MARK: Folders

    /// Creates the folder, with the one around it if needed, but never the place they belong to: a drive that is gone
    /// would become an ordinary folder that goes nowhere.
    public static func prepare(_ folder: URL) throws {
        guard try nearestFolder(to: folder).missing > 0 else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Writes a tiny file and removes it, in the folder or where it would be created. Nothing else tells whether a
    /// drive takes files.
    public static func probe(_ folder: URL) throws {
        let file = try nearestFolder(to: folder).existing.appending(path: ".nocthly-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("nocthly".utf8).write(to: file)
    }

    /// The folder to watch for something that is missing to come back.
    public static func nearestExisting(to folder: URL) -> URL {
        var folder = folder.standardizedFileURL
        while folder.path != "/", !isFolder(folder) { folder.deleteLastPathComponent() }
        return folder
    }

    /// Whether the folder is missing together with the place it belongs to, like a drive that is gone, and not only deleted.
    public static func isAway(_ folder: URL) -> Bool { (try? nearestFolder(to: folder)) == nil }

    public static func isFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    private static func nearestFolder(to folder: URL) throws -> (existing: URL, missing: Int) {
        let folder = folder.standardizedFileURL, existing = nearestExisting(to: folder)
        let missing = folder.pathComponents.count - existing.pathComponents.count
        // An ordinary file with the name of the folder also ends here.
        let next = missing > 0 ? folder.pathComponents[existing.pathComponents.count] : nil
        let isTaken = next.map { FileManager.default.fileExists(atPath: existing.appending(path: $0).path) } ?? false
        guard missing <= 2, !isTaken, missing == 0 || !holdsDrives(existing) else { throw Problem.missing(path: folder.path) }
        return (existing, missing)
    }

    /// Folders whose children are whole drives.
    private static func holdsDrives(_ folder: URL) -> Bool {
        folder.path == "/Volumes" || folder.path == "/"
            || ["CloudStorage", "Mobile Documents"].contains(folder.lastPathComponent)
            && folder.deletingLastPathComponent().lastPathComponent == "Library"
    }
}

extension FolderAccess.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missing(let path): L("A pasta \(path) não está disponível agora.", "The folder \(path) is not available now.")
        case .notResponding: L("O drive não respondeu a tempo.", "The drive did not answer in time.")
        }
    }
}
