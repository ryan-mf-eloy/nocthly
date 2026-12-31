import Foundation
import GRDB
import NocthlyCore

/// Takes the app's files to the general folder the person just chose: meetings, captures and, if they are kept as files,
/// notes. Anything else in the old folder stays.
public struct StorageMover: StorageMoving {
    /// Recordings are large and a drive can be slow.
    static let fileLimit: Duration = .seconds(600)

    private let database: NocthlyDatabase
    private let exporter: MeetingExporter
    private let mirror: NotesMirror?
    private let settings: @Sendable () -> AppSettings

    public init(
        database: NocthlyDatabase, exporter: MeetingExporter, mirror: NotesMirror? = nil, settings: @escaping @Sendable () -> AppSettings
    ) {
        self.database = database
        self.exporter = exporter
        self.mirror = mirror
        self.settings = settings
    }

    public func move(from: URL, to: URL) async throws -> Int {
        let from = from.standardizedFileURL, to = to.standardizedFileURL
        guard from.path != to.path else { return 0 }
        try await FolderAccess.run(in: to, within: FolderAccess.questionLimit) {
            try FolderAccess.prepare(to)
            try FolderAccess.probe(to)
        }
        var count = try await exporter.move(from: from, to: to)
        count.add(try await moveCaptures(from: from, to: to))
        count.add(try await moveNotes(from: from, to: to))
        // One that still has something is somebody else's.
        _ = try? await FolderAccess.run(in: from) {
            let areas = StorageArea.allCases.flatMap(\.folderNames).map { from.appending(path: $0, directoryHint: .isDirectory) }
            for folder in areas + [from] where !to.path.isInside(folder) { SafeFile.removeIfEmpty(folder) }
        }
        guard count.stayed == 0 else { throw StorageMoveError(moved: count.moved, stayed: count.stayed, reason: count.reason) }
        return count.moved
    }

    // MARK: Captures

    private func moveCaptures(from: URL, to: URL) async throws -> MoveCount {
        var count = MoveCount()
        let own = settings().capture.folder
        let rows = try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT id, path FROM capture ORDER BY createdAt").map { (id: $0["id"] as UUID, path: $0["path"] as String) }
        }
        let moving = rows.filter { row in
            row.path.isLeft(moving: from, to: to) && !(own.map { row.path.isInside($0) } ?? false)
        }
        guard !moving.isEmpty else { return count }
        let folder = try await FolderAccess.run(in: to) {
            let folder = StorageArea.captures.folder(in: to)
            try FolderAccess.prepare(folder)
            return folder
        }
        for (id, path) in moving {
            let source = URL(filePath: path, directoryHint: .notDirectory)
            do {
                let isThere = try await FolderAccess.run(in: from) {
                    if SafeFile.exists(source) { return true }
                    // A drive that is off has everything that was left in it.
                    guard FolderAccess.isFolder(from) else { throw FolderAccess.Problem.missing(path: from.path) }
                    return false
                }
                // Deleted in the Finder. There is nothing to take.
                guard isThere else { continue }
                let name = try await FolderAccess.run(in: to, within: Self.fileLimit) { try SafeFile.copy(source, to: folder) }
                let copy = folder.appending(path: name, directoryHint: .notDirectory)
                try await database.write([.captures]) {
                    try $0.execute(sql: "UPDATE capture SET path = ? WHERE id = ? AND path = ?", arguments: [copy.path, id, path])
                }
                try await FolderAccess.run(in: from) { try FileManager.default.removeItemIfPresent(at: source) }
                count.moved += 1
            } catch {
                count.stayed(1, because: error)
            }
        }
        return count
    }

    // MARK: Notes

    /// The mirror writes them in the new folder; what is left is to take the old ones away.
    private func moveNotes(from: URL, to: URL) async throws -> MoveCount {
        let settings = settings()
        guard let mirror, settings.notes.mirrorFolder == nil, settings.storage.keepsNotes else { return MoveCount() }
        let (old, new) = try await (
            FolderAccess.run(in: from) { StorageArea.notes.folder(in: from) },
            FolderAccess.run(in: to) {
                let folder = StorageArea.notes.folder(in: to)
                try FolderAccess.prepare(folder)
                return folder
            }
        )
        await mirror.setFolder(new)
        try await mirror.sync()
        return MoveCount(moved: try await mirror.leave(old))
    }
}

struct MoveCount: Hashable, Sendable {
    var moved = 0
    private(set) var stayed = 0
    private(set) var reason: String?

    init(moved: Int = 0) { self.moved = moved }

    mutating func stayed(_ count: Int, because error: (any Error)? = nil) {
        stayed += count
        reason = reason ?? error?.localizedDescription
    }

    mutating func add(_ other: MoveCount) {
        moved += other.moved
        stayed += other.stayed
        reason = reason ?? other.reason
    }
}

/// Some files had to stay where they were. They are all still there and in the app.
public struct StorageMoveError: LocalizedError, Hashable, Sendable {
    public var moved: Int
    public var stayed: Int
    public var reason: String?

    public var errorDescription: String? {
        let result = L("\(moved == 1 ? "1 arquivo foi" : "\(moved) arquivos foram") para a pasta nova e \(stayed) \(stayed == 1 ? "ficou" : "ficaram") na antiga.",
                       "\(moved == 1 ? "1 file" : "\(moved) files") went to the new folder and \(stayed) stayed in the old one.")
        return reason.map { "\(result) \($0)" } ?? result
    }
}
