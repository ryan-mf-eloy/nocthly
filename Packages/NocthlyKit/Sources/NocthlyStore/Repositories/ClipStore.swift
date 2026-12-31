import Foundation
import GRDB
import NocthlyCore

/// What was copied. What is heavy is a file in `Clips/<id>/`; the rest is in the database.
///
/// Backups take the pinned ones whole. The files of the others stay out: they are gone from here in days, and would be in
/// the backups for years.
public struct ClipStore: ClipsRepository, LinkPreviewsRepository {
    /// Bigger than this goes to a file, so that lists and searches stay quick.
    static let inlineLimit = 32 * 1024
    static let imageName = "image"
    /// The picture that the site of a link has for it.
    static let previewName = "preview"
    /// A text that is shown with at least this many bytes may be only the beginning of the one that was copied.
    static let shortenedLength = 50_000
    /// Everything but the content, which is only read to be pasted.
    static let columns = "id, kind, text, title, sourceID, sourceName, copiedAt, isPinned, hasFormatting, pixelWidth, pixelHeight, byteCount"

    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    // MARK: Reading

    public func clips(matching query: String, kind: Clip.Kind?, limit: Int) async throws -> [Clip] {
        // Code is copied all the time, and people look for its brackets and arrows.
        let search = SearchQuery(query, findsPunctuation: true)
        // Something was typed, but nothing that can be looked for.
        if search.isEmpty, !query.allSatisfy(\.isWhitespace) { return [] }
        return try await database.read { db in
            let (sql, arguments) = Self.request(search, kind: kind, limit: limit)
            return try Row.fetchAll(db, sql: sql, arguments: arguments).map(Clip.init(row:))
        }
    }

    static func request(_ search: SearchQuery, kind: Clip.Kind?, limit: Int) -> (sql: String, arguments: StatementArguments) {
        var sql = "SELECT \(columns) FROM clip WHERE true", arguments = StatementArguments()
        if let kind {
            sql += " AND kind = ?"
            arguments += [kind.rawValue]
        }
        if let pattern = search.pattern {
            sql += " AND pk IN (SELECT rowid FROM clip_search WHERE clip_search MATCH ?)"
            arguments += [pattern]
        }
        sql += search.symbolConditions(on: "text || ' ' || ifnull(title, '')")
        return (sql + " ORDER BY isPinned DESC, copiedAt DESC, pk DESC LIMIT ?", arguments + StatementArguments(search.symbols) + [max(limit, 0)])
    }

    public func clip(id: UUID) async throws -> Clip? {
        try await database.read { db in
            try Row.fetchOne(db, sql: "SELECT \(Self.columns) FROM clip WHERE id = ?", arguments: [id]).map(Clip.init(row:))
        }
    }

    public func kinds() async throws -> Set<Clip.Kind> {
        try await database.read { db in
            Set(try String.fetchAll(db, sql: "SELECT DISTINCT kind FROM clip").compactMap(Clip.Kind.init(rawValue:)))
        }
    }

    public func payload(of id: UUID) async throws -> ClipPayload? {
        let stored = try await database.read { db in
            try Data.fetchOne(db, sql: "SELECT payload FROM clip WHERE id = ?", arguments: [id])
        }
        return try stored.flatMap { try PropertyListDecoder().decode(StoredPayload.self, from: $0).payload(from: folder(of: id)) }
    }

    public func imageURL(for id: UUID) -> URL? {
        let url = folder(of: id).appending(path: Self.imageName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Writing

    @discardableResult
    public func save(_ clip: Clip, payload: ClipPayload) async throws -> Clip {
        let print = Self.fingerprint(of: clip, payload)
        return try await database.write([.clips]) { db in
            var clip = clip
            // In the same step as the writing, or one thing copied twice at the same time would be two.
            let known = try Row.fetchOne(db, sql: "SELECT id, isPinned, title FROM clip WHERE fingerprint = ?", arguments: [print])
            if let known {
                clip.id = known["id"]
                clip.isPinned = known["isPinned"]
                clip.title = clip.title ?? known["title"]
            }
            let isNew = known == nil, folder = self.folder(of: clip.id)
            // The files come first: a clip without its content is worse than a file nobody mentions, which is removed at the
            // next launch.
            let files = MutexBox<Set<String>>([])
            db.afterNextTransaction { _ in
                // Copied again from another app, it may not have the same formats.
                Self.removeFiles(besides: files.withLock { $0 }.union([Self.previewName]), in: folder)
            } onRollback: { _ in
                if isNew { try? FileManager.default.removeItemIfPresent(at: folder) }
            }
            let stored = try StoredPayload(payload, isImage: clip.kind == .image, in: folder)
            files.withLock { $0 = stored.files }
            Self.setBackup(of: folder, clip.isPinned)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try db.execute(sql: """
                INSERT INTO clip (
                    id, kind, text, title, sourceID, sourceName, copiedAt, isPinned, hasFormatting, pixelWidth, pixelHeight,
                    byteCount, fingerprint, payload
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    kind = excluded.kind, text = excluded.text, title = excluded.title, sourceID = excluded.sourceID,
                    sourceName = excluded.sourceName, copiedAt = excluded.copiedAt, hasFormatting = excluded.hasFormatting,
                    pixelWidth = excluded.pixelWidth, pixelHeight = excluded.pixelHeight, byteCount = excluded.byteCount,
                    fingerprint = excluded.fingerprint, payload = excluded.payload
                """, arguments: [
                    clip.id, clip.kind.rawValue, clip.text, clip.title, clip.source?.bundleID, clip.source?.name,
                    clip.copiedAt.stored, clip.isPinned, clip.hasFormatting, clip.pixelWidth, clip.pixelHeight,
                    clip.byteCount, print, try encoder.encode(stored),
                ])
            return clip
        }
    }

    public func setPinned(_ isPinned: Bool, id: UUID) async throws {
        try await database.write([.clips]) { db in
            try db.execute(sql: "UPDATE clip SET isPinned = ? WHERE id = ? AND isPinned IS NOT ?", arguments: [isPinned, id, isPinned])
        }
        Self.setBackup(of: folder(of: id), isPinned)
    }

    /// Nothing of it can be read from the database file afterwards: it may be a password that got through.
    public func delete(id: UUID) async throws {
        try await database.write([.clips]) { db in
            try db.execute(sql: "DELETE FROM clip WHERE id = ?", arguments: [id])
            try NocthlyDatabase.forgetWords(in: "clip_search", db)
        }
        await database.emptyLog()
        try FileManager.default.removeItemIfPresent(at: folder(of: id))
    }

    static let old = """
        SELECT id FROM (SELECT id, copiedAt, row_number() OVER (ORDER BY copiedAt DESC, pk DESC) AS place FROM clip WHERE isPinned = 0)
        WHERE copiedAt < ? OR place > ?
        """

    public func prune(copiedBefore date: Date?, keeping limit: Int) async throws {
        let arguments: StatementArguments = [date?.stored ?? -.greatestFiniteMagnitude, max(limit, 0)]
        // Most of the time there is nothing to do, and a write would wake whoever watches.
        guard try await database.read({ try UUID.fetchOne($0, sql: Self.old, arguments: arguments) }) != nil else { return }
        let gone = try await database.write([.clips]) { db in
            let gone = try UUID.fetchAll(db, sql: Self.old, arguments: arguments)
            for id in gone { try db.execute(sql: "DELETE FROM clip WHERE id = ?", arguments: [id]) }
            return gone
        }
        for id in gone { try FileManager.default.removeItemIfPresent(at: folder(of: id)) }
    }

    /// Puts right what an app that died halfway or a backup left: folders without a clip, and images without their file.
    ///
    /// Unlike the files of notes and meetings, these are not kept for a day, nor for a damaged database: the person may have
    /// erased what is in them, and nothing copied is meant to outlive its history.
    @discardableResult
    func removeLeftovers() async throws -> Int {
        // Inside a write, when no clip can be halfway into its folder.
        let count = try await database.write([.clips]) { db in
            let known = Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT id, kind FROM clip").map { row in
                (Self.folderName(of: row["id"]), (id: row["id"] as UUID, isImage: row["kind"] == Clip.Kind.image.rawValue))
            })
            let folders = (try? FileManager.default.contentsOfDirectory(atPath: database.clipsFolder.path)) ?? []
            let orphans = folders.filter { known[$0] == nil }
            for name in orphans { try FileManager.default.removeItemIfPresent(at: database.clipsFolder.appending(path: name)) }
            let broken = known.values.filter { $0.isImage && imageURL(for: $0.id) == nil }
            for clip in broken { try db.execute(sql: "DELETE FROM clip WHERE id = ?", arguments: [clip.id]) }
            SafeFile.removeIfEmpty(database.clipsFolder)
            // Those that were only too old wait for this.
            try NocthlyDatabase.forgetWords(in: "clip_search", db)
            return orphans.count + broken.count
        }
        await database.emptyLog()
        return count
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .clips) }

    // MARK: Links

    public func previews(of clips: [UUID]) async throws -> [UUID: LinkPreview] {
        guard !clips.isEmpty else { return [:] }
        return try await database.read { db in
            let places = repeatElement("?", count: clips.count).joined(separator: ", ")
            let rows = try Row.fetchAll(
                db, sql: "SELECT clipID, title, summary, siteName, hasImage FROM link_preview WHERE clipID IN (\(places))", arguments: StatementArguments(clips)
            )
            return Dictionary(uniqueKeysWithValues: rows.map { row in
                let id: UUID = row["clipID"]
                return (id, LinkPreview(title: row["title"], summary: row["summary"], siteName: row["siteName"], imageURL: row["hasImage"] ? picture(of: id) : nil))
            })
        }
    }

    /// Says nothing to who watches the clips: the list is the same, and who asked gets the answer.
    @discardableResult
    public func save(_ preview: LinkPreview, picture: Data?, of clip: UUID) async throws -> LinkPreview? {
        let folder = folder(of: clip), file = folder.appending(path: Self.previewName)
        return try await database.write([]) { db in
            guard let isPinned = try Bool.fetchOne(db, sql: "SELECT isPinned FROM clip WHERE id = ?", arguments: [clip]) else { return nil }
            db.afterNextTransaction { _ in } onRollback: { _ in try? FileManager.default.removeItemIfPresent(at: file) }
            if let picture {
                try NocthlyDatabase.makePrivateFolder(folder)
                try NocthlyDatabase.writePrivateFile(picture, to: file)
                Self.setBackup(of: folder, isPinned)
            }
            try db.execute(sql: """
                INSERT OR REPLACE INTO link_preview (clipID, title, summary, siteName, hasImage, fetchedAt) VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [clip, preview.title, preview.summary, preview.siteName, picture != nil, Date().stored])
            // A link that came without a title is found by the one of its page.
            if let title = preview.title { try db.execute(sql: "UPDATE clip SET title = ? WHERE id = ? AND title IS NULL", arguments: [title, clip]) }
            var kept = preview
            kept.imageURL = picture == nil ? nil : file
            return kept
        }
    }

    private func picture(of id: UUID) -> URL? {
        let url = folder(of: id).appending(path: Self.previewName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Files

    private static func folderName(of id: UUID) -> String { id.uuidString.lowercased() }

    private func folder(of id: UUID) -> URL {
        database.clipsFolder.appending(path: Self.folderName(of: id), directoryHint: .isDirectory)
    }

    private static func removeFiles(besides names: Set<String>, in folder: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !names.contains(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
        SafeFile.removeIfEmpty(folder)
    }

    private static func setBackup(of folder: URL, _ isIncluded: Bool) {
        guard FolderAccess.isFolder(folder) else { return }
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = !isIncluded
        try? folder.setResourceValues(values)
    }

    /// The same for things that a person would call the same: text counts by what it says, whatever its fonts.
    static func fingerprint(of clip: Clip, _ payload: ClipPayload) -> String {
        var hash = ContentHash()
        if clip.text.isEmpty {
            for item in payload.items { if let first = item.representations.first { hash.add(first.data) } }
        } else {
            // The text of a long one is only its beginning.
            let whole = payload.items.lazy.flatMap(\.representations).first { $0.type == "public.utf8-plain-text" }?.data
            let text = Data(clip.text.utf8)
            hash.add(whole.flatMap { $0.count > text.count && text.count >= shortenedLength ? $0 : nil } ?? text)
        }
        return "\(clip.kind.rawValue) \(hash.value)"
    }
}

/// FNV-1a over 128 bits, a word at a time. It tells copies apart; it protects nothing.
private struct ContentHash {
    private(set) var value: UInt128 = 0x6c62_272e_07bb_0142_62b8_2175_6295_c58d
    private static let prime: UInt128 = 0x0000_0000_0100_0000_0000_0000_0000_013B

    mutating func add(_ data: Data) {
        data.withUnsafeBytes { bytes in
            let whole = bytes.count - bytes.count % 8
            for offset in stride(from: 0, to: whole, by: 8) {
                add(UInt128(UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))))
            }
            for byte in bytes[whole...] { add(UInt128(byte)) }
        }
        add(UInt128(data.count))
    }

    private mutating func add(_ word: UInt128) { value = (value ^ word) &* Self.prime }
}

/// A payload with its heavy parts in files.
private struct StoredPayload: Codable {
    struct Part: Codable {
        var type: String
        var data: Data?
        /// The name of the file that has it.
        var file: String?
    }

    var items: [[Part]]
    var files: Set<String> { Set(items.joined().compactMap(\.file)) }

    /// Writes the files. The folder is made only when there is one.
    init(_ payload: ClipPayload, isImage: Bool, in folder: URL) throws {
        items = try payload.items.enumerated().map { item, content in
            try content.representations.enumerated().map { place, representation in
                // The first picture has a fixed name, for the lists to find it.
                let isPreview = isImage && item == 0 && place == 0
                guard isPreview || representation.data.count > ClipStore.inlineLimit else {
                    return Part(type: representation.type, data: representation.data)
                }
                // Named after what is in it, so that a file somebody mentions never becomes another one.
                var hash = ContentHash()
                hash.add(representation.data)
                let name = isPreview ? ClipStore.imageName : String(hash.value, radix: 36)
                try NocthlyDatabase.makePrivateFolder(folder)
                try NocthlyDatabase.writePrivateFile(representation.data, to: folder.appending(path: name))
                return Part(type: representation.type, file: name)
            }
        }
    }

    /// Without what lost its file, which can still be pasted some other way. `nil` when nothing is left.
    func payload(from folder: URL) throws -> ClipPayload? {
        let items = try items.map { parts in
            ClipPayload.Item(representations: try parts.compactMap { part in
                guard let file = part.file.map({ folder.appending(path: $0) }) else {
                    return ClipPayload.Representation(type: part.type, data: part.data ?? Data())
                }
                guard FileManager.default.fileExists(atPath: file.path) else { return nil }
                return ClipPayload.Representation(type: part.type, data: try Data(contentsOf: file))
            })
        }
        return items.allSatisfy(\.representations.isEmpty) ? nil : ClipPayload(items: items)
    }
}

private extension Clip {
    init(row: Row) throws {
        let app: String? = row["sourceID"]
        self.init(
            id: row["id"], kind: try .init(stored: row["kind"]), text: row["text"], title: row["title"],
            source: app.map { Source(bundleID: $0, name: row["sourceName"] ?? "") }, copiedAt: Date(stored: row["copiedAt"]),
            isPinned: row["isPinned"], hasFormatting: row["hasFormatting"], pixelWidth: row["pixelWidth"],
            pixelHeight: row["pixelHeight"], byteCount: row["byteCount"]
        )
    }
}
