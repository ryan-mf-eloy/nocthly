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
        var endedAt: Date?
        var project: MeetingLibrary.Project?
        /// Changes with anything that is written.
        var stamp: String
        var key: String { id.uuidString }
    }

    /// What there is to do in one folder of all meetings.
    private struct Work {
        var written: [State] = []
        /// Only their project changed.
        var moved: [State] = []
    }

    static let fileName = "exports.json"
    /// Failures in a folder until the rest of it waits for the next time.
    private static let toleratedFailures = 3

    private let database: NocthlyDatabase
    private let settings: @Sendable () -> AppSettings
    private let delay: Duration
    private let limit: Duration
    private let now: @Sendable () -> Date
    private let usualFolder: URL
    private var manifest: ExportManifest?
    private var lastPass: Task<Void, Never>?
    private var watcher: FolderWatcher?
    private var wakeUp: AsyncStream<Void>.Continuation?
    private var tasks: [Task<Void, Never>] = []

    /// - Parameters:
    ///   - delay: wait after a change, so that a burst of them becomes one pass.
    ///   - limit: the longest a meeting may take. A drive that takes longer is left for later.
    ///   - usualFolder: where they go while the person chose nothing.
    public init(
        database: NocthlyDatabase, delay: Duration = .seconds(5), limit: Duration = .seconds(120),
        now: @escaping @Sendable () -> Date = { Date() }, usualFolder: URL = AppSettings.standardStorageFolder,
        settings: @escaping @Sendable () -> AppSettings
    ) {
        self.database = database
        self.delay = delay
        self.limit = limit
        self.now = now
        self.usualFolder = usualFolder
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
        let meetings = database.changes(in: .meetings), projects = database.changes(in: .projects)
        wakeUp.yield()
        tasks = [
            Task { for await _ in meetings { wakeUp.yield() } },
            Task { for await _ in projects { wakeUp.yield() } },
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

    /// Forgets the meetings and the projects that no longer exist. Their folders are the person's and stay.
    public func prune() async throws {
        try await inTurn { exporter in
            let (states, projects) = try await exporter.states()
            try exporter.update { manifest in
                manifest.prune(to: Set(states.map(\.key)))
                let used = Set(manifest.meetings.values.compactMap(\.project))
                manifest.projects = manifest.projects.mapValues { $0.filter { projects[$0.key] != nil || used.contains($0.key) } }.filter { !$0.value.isEmpty }
            }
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
        let settings = settings()
        let (states, projects) = try await states()
        let isFirst = manifest == nil && !FileManager.default.fileExists(atPath: manifestFile.path)
        // Somebody who already has a folder of meetings lost the list, and goes on from there.
        let isNew = isFirst && settings.storage.folder == nil && !FolderAccess.isFolder(StorageArea.meetings.folder(in: usualFolder))
        let today = now()
        try update { manifest in
            manifest.prune(to: Set(states.map(\.key)))
            if isNew { manifest.since = today }
            // Choosing a folder asks for all of them, and so does turning this on again.
            if settings.storage.folder != nil || !settings.storage.keepsMeetings { manifest.since = nil }
        }
        let manifest = loadManifest()
        guard settings.storage.keepsMeetings else {
            watcher?.watch([])
            await removeExpired(after: settings.meetings.keepsDays)
            return report
        }

        var work: [String: Work] = [:], new: [State] = []
        for state in states where state.endedAt != nil {
            guard let known = manifest.meetings[state.key] else {
                if (state.endedAt ?? .distantFuture) >= (manifest.since ?? .distantPast) { new.append(state) }
                continue
            }
            if known.stamp != state.stamp {
                work[known.root, default: Work()].written.append(state)
            } else if known.project != state.project?.id {
                work[known.root, default: Work()].moved.append(state)
            }
        }
        // A project that was renamed or deleted, even with nothing else to do.
        for (root, folders) in manifest.projects where work[root] == nil {
            let isUpToDate = folders.allSatisfy { id, folder in projects[id].map { !folder.isOutdated(for: MeetingLibrary.baseName(for: $0)) } ?? false }
            if !isUpToDate { work[root] = Work() }
        }
        let due = Set((new + work.values.flatMap(\.written)).map(\.id))
        if !new.isEmpty {
            let general = settings.storage.folder ?? usualFolder
            do {
                let root = try await FolderAccess.run(in: general) { StorageArea.meetings.folder(in: general) }
                work[root.path, default: Work()].written += new
            } catch {
                report.failures.append(error.localizedDescription)
            }
        }
        for (root, work) in work.sorted(by: { $0.key < $1.key }) {
            await carryOut(work, in: URL(filePath: root, directoryHint: .isDirectory), projects: projects, userName: settings.general.userName, &report)
        }
        // Costs nothing while nothing changes, and only exists while something waits.
        watcher?.watch(Set(report.missing.map { FolderAccess.nearestExisting(to: URL(filePath: $0)).path }))
        // Last, and without those the folder did not take yet: the person was told that what is there stays.
        let written = loadManifest().meetings
        let waiting = states.filter { state in due.contains(state.id) && written[state.key]?.stamp != state.stamp }
        await removeExpired(after: settings.meetings.keepsDays, besides: Set(waiting.map(\.id)))
        return report
    }

    /// Here because a pass is made at launch, when a meeting changes and when the Mac wakes up, so no clock is needed.
    private func removeExpired(after days: Int, besides kept: Set<UUID> = []) async {
        guard days > 0 else { return }
        let limit = now().addingTimeInterval(-Double(days) * 86_400)
        _ = try? await MeetingStore(database: database).removeExpired(endedBefore: limit, besides: kept)
    }

    private func carryOut(_ work: Work, in root: URL, projects: [String: String], userName: String, _ report: inout Report) async {
        var library = MeetingLibrary(root: root, manifest: loadManifest()), failures = 0
        func failed(_ error: any Error) {
            // The others would only fail in the same way, or wait as long.
            failures += error is FolderAccess.Problem ? Self.toleratedFailures : 1
            if case .missing? = error as? FolderAccess.Problem { report.missing.insert(root.path) }
            report.failures.append(error.localizedDescription)
        }
        do { try await arrange(&library) { try $0.follow(projects) } } catch { failed(error) }
        // These first: they make the folder of all meetings again, if it was deleted.
        for state in work.written where failures < Self.toleratedFailures {
            do {
                guard let record = try await MeetingStore(database: database).record(id: state.id) else { continue }
                let meeting = MeetingFolder(record: record, images: database.meetingsFolder.appending(path: state.key), userName: userName)
                try await arrange(&library) { try $0.write(meeting, with: state.project, stamp: state.stamp) }
                report.written += 1
            } catch { failed(error) }
        }
        for state in work.moved where failures < Self.toleratedFailures {
            do { try await arrange(&library) { try $0.file(state.key, with: state.project) } } catch { failed(error) }
        }
        guard failures < Self.toleratedFailures else { return }
        do { try await arrange(&library) { $0.tidy(projects) } } catch { failed(error) }
    }

    /// Does one thing in the person's folder and writes down how it was left, also when it stopped halfway.
    /// - Parameter folder: where the work is, if not in the library itself.
    private func arrange(
        _ library: inout MeetingLibrary, in folder: URL? = nil, within limit: Duration? = nil,
        _ change: @escaping @Sendable (inout MeetingLibrary) throws -> Void
    ) async throws {
        let before = library
        let (after, problem) = try await FolderAccess.run(in: folder ?? library.root, within: limit ?? self.limit) { () -> (MeetingLibrary, (any Error)?) in
            var library = before
            do {
                try change(&library)
                return (library, nil)
            } catch {
                return (library, error)
            }
        }
        library = after
        try update { $0.put(after) }
        if let problem { throw problem }
    }

    private func states() async throws -> (meetings: [State], projects: [String: String]) {
        try await database.read { db in
            let projects = Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT id, name FROM project").map { row in
                ((row["id"] as UUID).uuidString, row["name"] as String)
            })
            // Insights only go to the files while there is no summary, which repeats them.
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, projectID, endedAt,
                    json_array(title, startedAt, attendees, summary,
                        (SELECT count(*) FROM segment WHERE meetingID = meeting.id),
                        (SELECT group_concat(hex(id)) FROM (SELECT id FROM shot WHERE meetingID = meeting.id ORDER BY time, pk)),
                        CASE WHEN summary = '' THEN (SELECT group_concat(kind || isDone || text || coalesce(owner, ''))
                            FROM (SELECT * FROM insight WHERE meetingID = meeting.id ORDER BY time, pk)) END) AS contents
                FROM meeting ORDER BY startedAt DESC
                """)
            let meetings = rows.map { row in
                let project = (row["projectID"] as UUID?)?.uuidString
                return State(
                    id: row["id"], endedAt: (row["endedAt"] as Double?).map(Date.init(stored:)),
                    project: project.flatMap { id in projects[id].map { .init(id: id, name: $0) } },
                    stamp: String(MirrorDocument.fingerprint(of: row["contents"]), radix: 36)
                )
            }
            return (meetings, projects)
        }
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
        let moving = loadManifest().meetings.filter { $0.value.root.isLeft(moving: from, to: to) }
        guard !moving.isEmpty else { return count }
        var new = MeetingLibrary(root: try await FolderAccess.run(in: to) { StorageArea.meetings.folder(in: to) }, manifest: loadManifest())
        for (root, meetings) in Dictionary(grouping: moving, by: \.value.root).sorted(by: { $0.key < $1.key }) {
            var old = MeetingLibrary(root: URL(filePath: root, directoryHint: .isDirectory), manifest: loadManifest())
            // Without this one the meetings still go, only not as those of a project.
            try? await arrange(&old, in: from) { try $0.follow([:]) }
            for (id, known) in meetings.sorted(by: { $0.key < $1.key }) {
                do {
                    try await arrange(&old, in: from) { library in
                        // A drive that is off has everything that was left in it.
                        guard FolderAccess.isFolder(from) else { throw FolderAccess.Problem.missing(path: from.path) }
                        library.locate(id)
                    }
                    guard let entry = old.meetings[id] else { continue }
                    let project = old.project(around: entry)
                    try await arrange(&new, in: to, within: StorageMover.fileLimit) { try $0.take(id, entry, of: project) }
                    old.forget(id)
                    guard let copy = new.meetings[id] else { continue }
                    count.moved += copy.files.count
                    let left = try await FolderAccess.run(in: from, within: limit) { Self.removeOriginals(of: entry, copiedTo: copy) }
                    if left > 0 { count.stayed(left) }
                } catch {
                    count.stayed(known.files.count, because: error)
                }
            }
            // The folders of the projects, without what was in them.
            try? await arrange(&old, in: from) { $0.tidy([:]) }
        }
        return count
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
