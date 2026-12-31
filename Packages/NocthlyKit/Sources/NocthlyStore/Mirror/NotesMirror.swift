import Foundation
import GRDB
import NocthlyCore

/// Keeps a folder of Markdown files and the notes equal, in both directions.
///
/// Each file carries its note's id in the front matter, so it can be renamed or moved inside the folder.
/// Files without an id are never read further, changed or removed.
public actor NotesMirror {
    public struct Report: Hashable, Sendable {
        /// Files created or updated.
        public var written = 0
        /// Notes created or updated from a file.
        public var imported = 0
        /// Notes created to keep the file's version when both sides had changed.
        public var conflicts = 0
        /// Files removed because their note was deleted.
        public var removed = 0
        /// Files that could not be synced, with the reason. They are tried again on the next sync.
        public var failures: [String] = []
        public init() {}
    }

    public enum Status: Hashable, Sendable {
        case off
        case synced(at: Date, Report)
        case failed(message: String)
    }

    private let database: NocthlyDatabase
    private let delay: Duration
    private var folder: URL?
    private var seenFiles: [String: MirrorPass.SeenFile] = [:]
    private var lastPass: Task<Report, any Error>?

    private var watcher: FolderWatcher?
    private var wake: AsyncStream<Void>.Continuation?
    private var tasks: [Task<Void, Never>] = []

    private let currentStatus = MutexBox<Status>(.off)
    private let statusChanges = ChangeBroadcaster<Status>()

    /// - Parameter delay: how long to wait after a change, so that a burst of saves becomes one sync and
    ///   other apps have time to finish writing.
    public init(database: NocthlyDatabase, folder: URL? = nil, delay: Duration = .seconds(1)) {
        self.database = database
        self.folder = folder?.resolvingSymlinksInPath()
        self.delay = delay
    }

    deinit {
        for task in tasks { task.cancel() }
    }

    /// Current value first, then every change.
    public nonisolated func status() -> AsyncStream<Status> {
        statusChanges.stream(startingWith: currentStatus.withLock { $0 })
    }

    /// Mirrors to another folder from now on; `nil` turns the mirror off. Files in the previous folder stay there.
    /// The same folder again is tried once more if it was not there.
    public func setFolder(_ folder: URL?) {
        let folder = folder?.resolvingSymlinksInPath()
        let hasFailed = if case .failed = currentStatus.withLock({ $0 }) { true } else { false }
        guard folder != self.folder || hasFailed else { return }
        self.folder = folder
        wake?.yield()
    }

    /// Syncs now, and again whenever a note or the folder changes. Does nothing when already started.
    public func start() {
        guard tasks.isEmpty else { return }
        let (wakeUps, wake) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.wake = wake
        watcher = FolderWatcher { wake.yield() }
        let noteChanges = database.changes(in: .notes)
        tasks = [
            Task { for await _ in noteChanges { wake.yield() } },
            Task { [weak self, delay] in
                // The status already tells the person about a failure.
                _ = try? await self?.sync()
                for await _ in wakeUps {
                    try? await Task.sleep(for: delay)
                    if Task.isCancelled { return }
                    _ = try? await self?.sync()
                }
            },
        ]
    }

    public func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        wake = nil
        watcher = nil
    }

    /// Brings both sides up to date. Calls made while one is running wait for their turn.
    @discardableResult
    public func sync() async throws -> Report {
        let previous = lastPass
        let pass = Task {
            _ = await previous?.result
            return try await runPass()
        }
        lastPass = pass
        return try await pass.value
    }

    /// Drops what is known about folders used before. The current one still needs it, or files that stay in it
    /// would bring erased notes back.
    func forgetPreviousFolders() async throws {
        try await database.write([]) { [current = folder?.path ?? ""] db in
            try db.execute(sql: "DELETE FROM mirrored_note WHERE folder <> ?", arguments: [current])
        }
    }

    /// Removes what this app wrote in a folder it no longer mirrors, once the current one has the same notes.
    /// Files of others, and those edited there since, stay.
    /// - Returns: how many notes left.
    func leave(_ folder: URL) async throws -> Int {
        let folder = folder.resolvingSymlinksInPath()
        guard let current = self.folder, folder != current, FolderAccess.isFolder(folder) else { return 0 }
        var pass = MirrorPass(database: database, folder: folder)
        return try await pass.leave(for: current)
    }

    private func runPass() async throws -> Report {
        guard let folder else {
            seenFiles = [:]
            watcher?.watch([])
            publish(.off)
            return Report()
        }
        do {
            // A drive that does not answer would hold whoever waits for this, such as the person erasing their notes.
            _ = try await FolderAccess.run(in: folder) { FolderAccess.isFolder(folder) }
            var pass = MirrorPass(database: database, folder: folder, seenFiles: seenFiles)
            try await pass.run()
            seenFiles = pass.seenFiles
            watcher?.watch(pass.pathsToWatch)
            publish(.synced(at: Date(), pass.report))
            return pass.report
        } catch {
            // Costs nothing until the folder is back.
            let place = try? await FolderAccess.run(in: folder) { FolderAccess.nearestExisting(to: folder).path }
            if let place { watcher?.watch([place]) }
            publish(.failed(message: error.localizedDescription))
            throw error
        }
    }

    private func publish(_ status: Status) {
        currentStatus.withLock { $0 = status }
        statusChanges.send(status)
    }
}
