import Foundation
import GRDB
import NocthlyCore

/// The files of the conversations. Each is in `Files/<id>/` next to the database, under its own name, with what was read
/// from it beside it. They belong to the messages that mention them, and there is no other list of them.
public struct AttachmentStore: AttachmentsRepository {
    private static let contentName = ".content"
    /// A big file may come from a slow disk, or down from a cloud drive first.
    private static let copyLimit = Duration.seconds(600)

    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func add(_ file: FileAttachment, from url: URL) async throws {
        let root = database.filesFolder, folder = folder(of: file.id)
        // The copy of a link would only be another link.
        let source = url.resolvingSymlinksInPath(), copy = folder.appending(path: Self.safeName(file.name))
        do {
            try await FolderAccess.run(in: source.deletingLastPathComponent(), within: Self.copyLimit) {
                try NocthlyDatabase.makePrivateFolder(root)
                try NocthlyDatabase.makePrivateFolder(folder)
                try FileManager.default.copyItem(at: source, to: copy)
                // One that was locked in the Finder could never be removed.
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: copy.path)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
            }
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItemIfPresent(at: folder)
            throw error
        }
    }

    public func url(for id: UUID) async -> URL? {
        let folder = folder(of: id)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.first { $0 != Self.contentName && $0 != ".DS_Store" }.map { folder.appending(path: $0) }
    }

    public func content(of id: UUID) async throws -> FileContent? {
        let file = folder(of: id).appending(path: Self.contentName)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(FileContent.self, from: Data(contentsOf: file))
    }

    /// - Throws: when the file was removed meanwhile. Its content does not stay behind.
    public func save(_ content: FileContent, of id: UUID) async throws {
        try NocthlyDatabase.writePrivateFile(JSONEncoder().encode(content), to: folder(of: id).appending(path: Self.contentName))
    }

    public func delete(id: UUID) async throws { try FileManager.default.removeItemIfPresent(at: folder(of: id)) }

    // MARK: Without a message

    /// Removes the files that no message mentions.
    /// - Parameters:
    ///   - candidates: looks only at these. `nil` looks at all.
    ///   - age: younger files are kept: their question may not be asked yet.
    @discardableResult
    func removeOrphans(among candidates: Set<UUID>? = nil, olderThan age: TimeInterval) async throws -> Int {
        let folders = FileManager.default.items(in: database.filesFolder, olderThan: age).filter { folder in
            UUID(uuidString: folder.lastPathComponent).map { candidates?.contains($0) ?? true } ?? false
        }
        guard !folders.isEmpty, database.damagedFiles.isEmpty else { return 0 }
        let orphans = try await database.read { db in
            var orphans = Dictionary(uniqueKeysWithValues: folders.map { ($0.lastPathComponent, $0) })
            let messages = try String.fetchCursor(db, sql: "SELECT parts FROM message WHERE \(Self.mentionsFiles)")
            while !orphans.isEmpty, let parts = try messages.next() { orphans = orphans.filter { !parts.contains($0.key) } }
            return Array(orphans.values)
        }
        for folder in orphans { try FileManager.default.removeItemIfPresent(at: folder) }
        return orphans.count
    }

    /// Those of a conversation. For who is about to delete it.
    static func files(of conversationID: UUID, _ db: Database) throws -> Set<UUID> {
        let messages = try String.fetchAll(db, sql: "SELECT parts FROM message WHERE conversationID = ? AND \(mentionsFiles)", arguments: [conversationID])
        return try Set(messages.flatMap { try JSONColumn.decode([MessagePart].self, from: $0) }.compactMap { if case .file(let file) = $0 { file.id } else { nil } })
    }

    /// Leaves out the messages with only text and pictures, which can be large.
    private static let mentionsFiles = "instr(parts, '\"file\":') > 0"

    private func folder(of id: UUID) -> URL { database.filesFolder.appending(path: id.uuidString) }

    private static func safeName(_ name: String) -> String {
        let name = String(name.map { $0 == "/" || $0 == "\0" ? "-" : $0 })
        return ["", ".", "..", contentName, ".DS_Store"].contains(name) ? "file" : name
    }
}
