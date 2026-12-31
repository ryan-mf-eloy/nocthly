import Foundation
import GRDB
import NocthlyCore

/// Images inside notes, kept in `Attachments/` next to the database.
public struct NoteAttachments: NoteImageStoring {
    static let folderName = "Attachments"
    private static let fileExtensions = [
        "image/png": "png", "image/jpeg": "jpg", "image/heic": "heic", "image/gif": "gif", "image/webp": "webp", "image/tiff": "tiff",
    ]

    private let database: NocthlyDatabase
    var folder: URL { database.folder.appending(path: Self.folderName) }

    public init(database: NocthlyDatabase) { self.database = database }

    public func save(_ image: ImageAttachment) throws -> String {
        guard let fileExtension = Self.fileExtensions[image.mimeType.lowercased()] else {
            throw StoreError.unsupportedImage(mimeType: image.mimeType)
        }
        try NocthlyDatabase.makePrivateFolder(folder)
        let name = "\(UUID().uuidString.lowercased()).\(fileExtension)"
        try image.data.write(to: folder.appending(path: name), options: .atomic)
        return "\(Self.folderName)/\(name)"
    }

    public func url(for path: String) -> URL? {
        Self.name(in: path).map { folder.appending(path: $0) }
    }

    /// The file name in a path such as "Attachments/image%201.png". `nil` for any other destination.
    static func name(in path: String) -> String? {
        let prefix = folderName + "/"
        guard path.hasPrefix(prefix), let name = String(path.dropFirst(prefix.count)).removingPercentEncoding,
              !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\0")
        else { return nil }
        return name
    }

    /// Removes files that no note mentions.
    /// - Parameter age: younger files are kept: their note may not be saved yet, or may come back with undo.
    @discardableResult
    public func removeOrphans(olderThan age: TimeInterval = 86_400) async throws -> Int {
        let files = FileManager.default.items(in: folder, olderThan: age)
        guard !files.isEmpty, database.damagedFiles.isEmpty else { return 0 }
        let orphans = try await database.read { db in
            // Looks for the bare name instead of parsing links, so an unusual way to embed an image never loses it.
            var orphans = Dictionary(uniqueKeysWithValues: files.map { ($0.lastPathComponent, $0) })
            let bodies = try String.fetchCursor(db, sql: "SELECT body FROM note WHERE instr(body, ?) > 0", arguments: [Self.folderName + "/"])
            while !orphans.isEmpty, let body = try bodies.next() {
                let decoded = body.removingPercentEncoding ?? body
                orphans = orphans.filter { !body.contains($0.key) && !decoded.contains($0.key) }
            }
            return Array(orphans.values)
        }
        for file in orphans { try FileManager.default.removeItemIfPresent(at: file) }
        return orphans.count
    }
}
