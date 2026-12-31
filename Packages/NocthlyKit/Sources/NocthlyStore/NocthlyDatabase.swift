import Foundation
import GRDB
import NocthlyCore

/// The app's SQLite file, plus the folders for files that belong to its records.
public final class NocthlyDatabase: Sendable {
    enum Area: CaseIterable, Sendable { case notes, conversations, meetings, captures, projects, clips, glossary, memories, knowledge }

    public static let fileName = "nocthly.sqlite"
    private static let damagedPrefix = "damaged-"

    /// Holds the database, `Meetings/`, `Attachments/` and `Clips/`.
    public let folder: URL
    let writer: any DatabaseWriter
    private let broadcasters = Dictionary(uniqueKeysWithValues: Area.allCases.map { ($0, ChangeBroadcaster<Void>()) })

    /// Opens or creates `nocthly.sqlite` in `folder`, readable only by the current user.
    public convenience init(folder: URL) throws {
        try Self.makePrivateFolder(folder)
        let file = folder.appending(path: Self.fileName)
        try Self.makePrivateFile(file)
        try self.init(writer: DatabasePool(path: file.path, configuration: Self.configuration), folder: folder)
    }

    /// Nothing is written to disk except meeting images and attachments, which go to `folder`.
    public static func inMemory(folder: URL? = nil) throws -> NocthlyDatabase {
        let folder = folder ?? FileManager.default.temporaryDirectory.appending(path: "nocthly-\(UUID().uuidString)")
        return try NocthlyDatabase(writer: DatabaseQueue(configuration: configuration), folder: folder)
    }

    /// Opens the database. A file SQLite cannot read is renamed and replaced by an empty one, so the app still starts.
    /// - Returns: also the renamed file, when that happened.
    public static func openReplacingDamaged(folder: URL) throws -> (database: NocthlyDatabase, damagedFile: URL?) {
        do {
            return (try NocthlyDatabase(folder: folder), nil)
        } catch let error as DatabaseError where [.SQLITE_CORRUPT, .SQLITE_NOTADB].contains(error.resultCode) {
            let name = "\(damagedPrefix)\(Int(Date().timeIntervalSince1970))-\(fileName)"
            for suffix in ["", "-wal", "-shm"] {
                let source = folder.appending(path: fileName + suffix)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                try FileManager.default.moveItem(at: source, to: folder.appending(path: name + suffix))
            }
            return (try NocthlyDatabase(folder: folder), folder.appending(path: name))
        } catch let error as DatabaseError {
            throw StoreError(error)
        }
    }

    /// Files put aside by `openReplacingDamaged`, with their logs.
    var damagedFiles: [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(Self.damagedPrefix) && $0.contains(Self.fileName) }.map { folder.appending(path: $0) }
    }

    private init(writer: any DatabaseWriter, folder: URL) throws {
        let migrator = Schema.migrator
        if try writer.read(migrator.hasBeenSuperseded) { throw StoreError.newerVersion }
        try writer.writeWithoutTransaction { db in
            // GRDB asks for less, and then "a transaction might roll back following a power loss": minutes of a meeting. macOS
            // only takes the data to the disk itself with the second one. There are few writes, and nobody waits for them.
            try db.execute(sql: "PRAGMA synchronous = FULL")
            try db.execute(sql: "PRAGMA fullfsync = ON")
        }
        do {
            try migrator.migrate(writer)
        } catch {
            // Nothing needs the last one to work, so a full disk or a damaged index is no reason to keep the person out, or to
            // put all they have aside. It is tried again the next time.
            guard try writer.read(migrator.appliedMigrations).contains(Schema.required) else { throw error }
        }
        self.writer = writer
        self.folder = folder
    }

    private static var configuration: Configuration {
        var configuration = Configuration()
        configuration.label = "app.nocthly.store"
        configuration.busyMode = .timeout(5)
        configuration.maximumReaderCount = 3
        configuration.prepareDatabase { db in
            // Deleted conversations and transcripts must not stay readable in the file.
            try db.execute(sql: "PRAGMA secure_delete = ON")
        }
        return configuration
    }

    // MARK: Access

    func read<T: Sendable>(_ value: @escaping @Sendable (Database) throws -> T) async throws -> T {
        do { return try await writer.read(value) } catch let error as DatabaseError { throw StoreError(error) }
    }

    /// Runs one transaction and tells listeners when it changed something.
    /// It finishes even when the calling task is cancelled: closing a screen must not lose its last save.
    @discardableResult
    func write<T: Sendable>(_ areas: Set<Area>, _ updates: @escaping @Sendable (Database) throws -> T) async throws -> T {
        let (value, changed) = try await Task { [writer] in
            do {
                return try await writer.write { db in
                    let before = db.totalChangesCount
                    let value = try updates(db)
                    return (value, db.totalChangesCount != before)
                }
            } catch let error as DatabaseError {
                throw StoreError(error)
            }
        }.value
        if changed {
            for area in areas { broadcasters[area]?.send(()) }
        }
        return value
    }

    /// For what is not in the tables, such as the files of a conversation.
    func announce(_ area: Area) { broadcasters[area]?.send(()) }

    /// The index only marks what is gone, and keeps its words for as long as it likes. Made again it does not have them.
    ///
    /// SQLite has an option for this, "secure-delete", which is not to be trusted yet: with it the integrity check of 3.51
    /// still reports a damaged index, and its authors were correcting wrong results and words left behind until November 2026.
    static func forgetWords(in index: String, _ db: Database) throws {
        try db.execute(sql: "INSERT INTO \(index)(\(index)) VALUES ('rebuild')")
    }

    /// The same after a deletion that is already done, which this neither delays nor undoes. What fails here is done by the
    /// next deletion.
    func forgetWords(in index: String) async {
        _ = try? await write([]) { try Self.forgetWords(in: index, $0) }
        await emptyLog()
    }

    /// What was erased is zeros in the file by now, but the log still has it as it was. Waits for whoever is reading.
    func emptyLog() async {
        try? await writer.barrierWriteWithoutTransaction { db in _ = try db.checkpoint(.truncate) }
    }

    func changes(in area: Area) -> AsyncStream<Void> {
        broadcasters[area]?.stream() ?? AsyncStream { $0.finish() }
    }

    // MARK: Files

    var meetingsFolder: URL { folder.appending(path: "Meetings") }
    var clipsFolder: URL { folder.appending(path: "Clips") }
    var filesFolder: URL { folder.appending(path: "Files") }

    static func makePrivateFolder(_ url: URL) throws {
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: permissions)
        try FileManager.default.setAttributes(permissions, ofItemAtPath: url.path)
    }

    static func writePrivateFile(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// SQLite gives its log the permissions of the database, and takes an empty file for a new one.
    private static func makePrivateFile(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return try writePrivateFile(Data(), to: url) }
        for path in ["", "-wal", "-shm"].map({ url.path + $0 }) where FileManager.default.fileExists(atPath: path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
    }

    /// Removes the files that no record refers to. Meant to run once per launch.
    /// - Parameter age: younger attachments, files and meetings are kept, because what refers to them may not be saved yet, or may be restored by undo.
    /// - Returns: how many were removed. None of those three while a damaged database is kept: its records may still need them.
    @discardableResult
    public func removeOrphanedFiles(olderThan age: TimeInterval = 86_400) async throws -> Int {
        try await NoteAttachments(database: self).removeOrphans(olderThan: age)
            + MeetingStore(database: self).removeOrphanedFolders(olderThan: age)
            + ClipStore(database: self).removeLeftovers()
            + AttachmentStore(database: self).removeOrphans(olderThan: age)
    }
}

extension FileManager {
    /// Visible items directly inside `folder` that were last modified more than `age` seconds ago.
    func items(in folder: URL, olderThan age: TimeInterval) -> [URL] {
        let names = (try? contentsOfDirectory(atPath: folder.path)) ?? []
        let limit = Date(timeIntervalSinceNow: -age)
        return names.filter { !$0.hasPrefix(".") }.map { folder.appending(path: $0) }.filter { url in
            guard let modified = (try? attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return false }
            return modified <= limit
        }
    }

    func removeItemIfPresent(at url: URL) throws {
        do {
            try removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already gone.
        }
    }
}

// MARK: - Columns

extension Date {
    init(stored seconds: Double) { self.init(timeIntervalSinceReferenceDate: seconds) }
    var stored: Double { timeIntervalSinceReferenceDate }
}

/// Values kept as JSON text in a column.
enum JSONColumn {
    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func decode<T: Decodable>(_ type: T.Type = T.self, from text: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(text.utf8))
    }
}
