import Foundation
import GRDB
import NocthlyCore

/// Keeps a folder for each finished meeting in the person's own folder: its images, its notes and its transcript.
///
/// One direction only: what the person changes there stays there. When the folder is not available, for example because
/// a drive is signed out, the meetings wait, and are written at the next launch, change or return of the folder.
public actor MeetingExporter {
    public struct Report: Hashable, Sendable {
        /// Meetings whose folder was written.
        public var written = 0
        /// Folders that are not there now.
        public var missing: Set<String> = []
        public var failures: [String] = []
        public init() {}
    }

    private struct State: Sendable {
        var id: UUID
        var isFinished: Bool
        /// Changes with anything that is written.
        var stamp: String
    }

    static let fileName = "exports.json"
    /// Failures in a folder until the rest of it waits for the next time.
    private static let toleratedFailures = 3

    private let database: NocthlyDatabase
    private let settings: @Sendable () -> AppSettings
    private let delay: Duration
    private let limit: Duration
    private var manifest: ExportManifest?
    private var lastPass: Task<Void, Never>?
    private var watcher: FolderWatcher?
    private var wakeUp: AsyncStream<Void>.Continuation?
    private var tasks: [Task<Void, Never>] = []

    /// - Parameters:
    ///   - delay: wait after a change, so that a burst of them becomes one pass.
    ///   - limit: the longest a meeting may take. A drive that takes longer is left for later.
    public init(
        database: NocthlyDatabase, delay: Duration = .seconds(5), limit: Duration = .seconds(120),
        settings: @escaping @Sendable () -> AppSettings
    ) {
        self.database = database
        self.delay = delay
        self.limit = limit
        self.settings = settings
    }

    deinit { for task in tasks { task.cancel() } }

    // MARK: When

    /// Writes what is missing, and again whenever a meeting changes. Does nothing when already started.
    public func start() {
        guard tasks.isEmpty else { return }
        let (wakeUps, wakeUp) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.wakeUp = wakeUp
        watcher = FolderWatcher { wakeUp.yield() }
        let changes = database.changes(in: .meetings)
        wakeUp.yield()
        tasks = [
            Task { for await _ in changes { wakeUp.yield() } },
            Task { [weak self, delay] in
                for await _ in wakeUps {
                    guard (try? await Task.sleep(for: delay)) != nil else { return }
                    _ = try? await self?.sync()
                }
            },
        ]
    }

    /// Something that decides where or whether to write may have changed: a setting, the network, a drive.
    public func wake() { wakeUp?.yield() }

    public func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        wakeUp = nil
        watcher = nil
    }

    // MARK: Passes

    /// Brings the folders up to date. Calls made while one is running wait for their turn.
    @discardableResult
    public func sync() async throws -> Report { try await inTurn { try await $0.runPass() } }

    /// Forgets the meetings that no longer exist. Their folders are the person's and stay.
    public func prune() async throws {
        try await inTurn { exporter in
            let states = try await exporter.states()
            try exporter.prune(to: states)
        }
    }

    private func inTurn<Value: Sendable>(_ work: @escaping @Sendable (isolated MeetingExporter) async throws -> Value) async throws -> Value {
        let previous = lastPass
        let pass = Task {
            await previous?.value
            return try await work(self)
        }
        lastPass = Task { _ = await pass.result }
        return try await pass.value
    }

    private func runPass() async throws -> Report {
        var report = Report()
        let states = try await states()
        try prune(to: states)
        let settings = settings()
        guard settings.storage.keepsMeetings else {
            watcher?.watch([])
            return report
        }

        let known = loadManifest().meetings
        var newRoot: URL?, failures: [String: Int] = [:]
        for state in states where state.isFinished && known[state.id.uuidString]?.stamp != state.stamp {
            let entry = known[state.id.uuidString]
            do {
                let root: URL
                if let entry {
                    root = URL(filePath: entry.root, directoryHint: .isDirectory)
                } else if let newRoot {
                    root = newRoot
                } else {
                    let general = settings.storageFolder
                    root = try await FolderAccess.run(in: general) { StorageArea.meetings.folder(in: general) }
                    newRoot = root
                }
                guard failures[root.path, default: 0] < Self.toleratedFailures else { continue }
                guard let record = try await MeetingStore(database: database).record(id: state.id) else { continue }
                let folder = MeetingFolder(
                    root: root, record: record, images: database.meetingsFolder.appending(path: state.id.uuidString),
                    userName: settings.general.userName
                )
                do {
                    let written = try await FolderAccess.run(in: root, within: limit) { try folder.write(entry, stamp: state.stamp) }
                    try update { $0.meetings[state.id.uuidString] = written }
                    report.written += 1
                } catch {
                    // The others would only fail in the same way, or wait as long.
                    failures[root.path, default: 0] += error is FolderAccess.Problem ? Self.toleratedFailures : 1
                    if case .missing? = error as? FolderAccess.Problem { report.missing.insert(root.path) }
                    throw error
                }
            } catch {
                report.failures.append(error.localizedDescription)
                // The general folder itself did not answer.
                if entry == nil, newRoot == nil { break }
            }
        }
        // Costs nothing while nothing changes, and only exists while something waits.
        watcher?.watch(Set(report.missing.map { FolderAccess.nearestExisting(to: URL(filePath: $0)).path }))
        return report
    }

    private func states() async throws -> [State] {
        try await database.read { db in
            // Insights only go to the files while there is no summary, which repeats them.
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, endedAt IS NOT NULL AS isFinished,
                    json_array(title, startedAt, attendees, summary,
                        (SELECT count(*) FROM segment WHERE meetingID = meeting.id),
                        (SELECT group_concat(hex(id)) FROM (SELECT id FROM shot WHERE meetingID = meeting.id ORDER BY time, pk)),
                        CASE WHEN summary = '' THEN (SELECT group_concat(kind || isDone || text || coalesce(owner, ''))
                            FROM (SELECT * FROM insight WHERE meetingID = meeting.id ORDER BY time, pk)) END) AS contents
                FROM meeting ORDER BY startedAt DESC
                """)
            return rows.map { row in
                State(id: row["id"], isFinished: row["isFinished"], stamp: String(MirrorDocument.fingerprint(of: row["contents"]), radix: 36))
            }
        }
    }

    private func prune(to states: [State]) throws {
        let ids = Set(states.map(\.id.uuidString))
        try update { $0.meetings = $0.meetings.filter { ids.contains($0.key) } }
    }

    // MARK: Manifest

    private var manifestFile: URL { database.folder.appending(path: Self.fileName) }

    private func loadManifest() -> ExportManifest {
        if let manifest { return manifest }
        let loaded = ExportManifest(contentsOf: manifestFile)
        manifest = loaded
        return loaded
    }

    private func update(_ change: (inout ExportManifest) -> Void) throws {
        let old = loadManifest()
        var new = old
        change(&new)
        guard new != old else { return }
        manifest = new
        try NocthlyDatabase.makePrivateFolder(database.folder)
        try new.write(to: manifestFile)
    }

    // MARK: Moving

    /// Takes the folders of all meetings from one general folder to another.
    func move(from: URL, to: URL) async throws -> MoveCount {
        try await inTurn { try await $0.runMove(from: from, to: to) }
    }

    private func runMove(from: URL, to: URL) async throws -> MoveCount {
        var count = MoveCount()
        let moving = loadManifest().meetings.filter { $0.value.root.isLeft(moving: from, to: to) }.sorted { $0.key < $1.key }
        guard !moving.isEmpty else { return count }
        let root = try await FolderAccess.run(in: to) { StorageArea.meetings.folder(in: to) }
        for (id, known) in moving {
            var entry = known
            do {
                entry = try await FolderAccess.run(in: from, within: limit) { try Self.located(known, of: id, in: from) }
                let copy = try await FolderAccess.run(in: to, within: StorageMover.fileLimit) { [entry] in try Self.copy(entry, to: root) }
                try update { $0.meetings[id] = copy }
                count.moved += copy.files.count
                let left = try await FolderAccess.run(in: from, within: limit) { [entry] in Self.removeOriginals(of: entry, copiedTo: copy) }
                if left > 0 { count.stayed(left) }
            } catch {
                count.stayed(entry.files.count, because: error)
            }
        }
        return count
    }

    /// Where the folder of a meeting is now, since the person may have renamed it.
    private static func located(_ entry: ExportManifest.Entry, of id: String, in general: URL) throws -> ExportManifest.Entry {
        guard !FolderAccess.isFolder(entry.url) else { return entry }
        // A drive that is off has everything that was left in it.
        guard FolderAccess.isFolder(general) else { throw FolderAccess.Problem.missing(path: general.path) }
        let root = URL(filePath: entry.root, directoryHint: .isDirectory)
        guard FolderAccess.isFolder(root), let id = UUID(uuidString: id), let name = try MeetingFolder.name(of: id, in: root) else { return entry }
        var entry = entry
        entry.folder = name
        entry.baseName = ""
        return entry
    }

    /// What the person changed in one of the files goes along.
    private static func copy(_ entry: ExportManifest.Entry, to root: URL) throws -> ExportManifest.Entry {
        var copy = entry
        copy.root = root.path
        copy.files = [:]
        // Deleted by the person.
        guard FolderAccess.isFolder(entry.url) else { return copy }
        try FolderAccess.prepare(root)
        for name in MirrorFileName.numbered(entry.folder) where !SafeFile.exists(root.appending(path: name)) {
            copy.folder = name
            break
        }
        try FileManager.default.createDirectory(at: copy.url, withIntermediateDirectories: false)
        for (role, file) in entry.files {
            let source = entry.url.appending(path: file.name)
            guard SafeFile.exists(source) else { continue }
            copy.files[role] = .init(name: try SafeFile.copy(source, to: copy.url), fingerprint: file.fingerprint)
        }
        return copy
    }

    /// - Returns: how many had to stay.
    private static func removeOriginals(of entry: ExportManifest.Entry, copiedTo copy: ExportManifest.Entry) -> Int {
        let left = copy.files.count { role, file in
            guard let original = entry.files[role].map({ entry.url.appending(path: $0.name) }) else { return false }
            // Still the same as what was copied, or somebody is writing in it right now.
            guard SafeFile.isSame(original, copy.url.appending(path: file.name)) else { return true }
            return (try? FileManager.default.removeItemIfPresent(at: original)) == nil
        }
        SafeFile.removeIfEmpty(entry.url)
        return left
    }
}

extension String {
    /// Whether this path is a folder or something in it.
    func isInside(_ folder: URL) -> Bool { self == folder.path || hasPrefix(folder.path.hasSuffix("/") ? folder.path : folder.path + "/") }

    /// Whether moving a folder takes this path along. One folder can be inside the other.
    func isLeft(moving from: URL, to: URL) -> Bool { isInside(from) && !(to.path.isInside(from) && isInside(to)) }
}
