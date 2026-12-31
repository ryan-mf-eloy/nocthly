import Foundation
import GRDB
import NocthlyCore

/// What was copied. What is heavy is a file in `Clips/<id>/`; the rest is in the database.
public struct ClipStore: ClipsRepository {
    /// Bigger than this goes to a file, so that lists and searches stay quick.
    static let inlineLimit = 32 * 1024
    static let imageName = "image"

    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    // MARK: Reading

    public func clips(matching query: String, kind: Clip.Kind?, limit: Int) async throws -> [Clip] {
        let search = SearchQuery(query), limit = max(limit, 0)
        // Something was typed, but nothing that can be looked for.
        if search.isEmpty, !query.allSatisfy(\.isWhitespace) { return [] }
        return try await database.read { db in
            let match = search.pattern == nil ? "?1 IS NULL" : "pk IN (SELECT rowid FROM clip_search WHERE clip_search MATCH ?1)"
            return try Row.fetchAll(db, sql: """
                SELECT * FROM clip WHERE \(match) AND (?2 IS NULL OR kind = ?2)\(search.symbolConditions(on: "text"))
                ORDER BY isPinned DESC, copiedAt DESC, pk DESC LIMIT ?
                """, arguments: [search.pattern, kind?.rawValue] + StatementArguments(search.symbols) + [limit]
            ).map(Clip.init(row:))
        }
    }

    public func clip(id: UUID) async throws -> Clip? {
        try await database.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM clip WHERE id = ?", arguments: [id]).map(Clip.init(row:))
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
        return try stored.map { try PropertyListDecoder().decode(StoredPayload.self, from: $0).payload(from: folder(of: id)) }
    }

    public func imageURL(for id: UUID) -> URL? {
        let url = folder(of: id).appending(path: Self.imageName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Writing

    @discardableResult
    public func save(_ clip: Clip, payload: ClipPayload) async throws -> Clip {
        let print = Self.fingerprint(of: clip, payload)
        var clip = clip
        let known = try await database.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM clip WHERE fingerprint = ?", arguments: [print]).map(Clip.init(row:))
        }
        if let known {
            clip.id = known.id
            clip.isPinned = known.isPinned
        }
        // The files come first: a clip without its content is worse than a file nobody mentions, which is cleaned later.
        let stored = try StoredPayload(payload, isImage: clip.kind == .image, in: folder(of: clip.id))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(stored), saved = clip
        try await database.write([.clips]) { db in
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
                    saved.id, saved.kind.rawValue, saved.text, saved.title, saved.source?.bundleID, saved.source?.name,
                    saved.copiedAt.stored, saved.isPinned, saved.hasFormatting, saved.pixelWidth, saved.pixelHeight,
                    saved.byteCount, print, data,
                ])
        }
        return saved
    }

    public func setPinned(_ isPinned: Bool, id: UUID) async throws {
        try await database.write([.clips]) { db in
            try db.execute(sql: "UPDATE clip SET isPinned = ? WHERE id = ? AND isPinned IS NOT ?", arguments: [isPinned, id, isPinned])
        }
    }

    public func delete(id: UUID) async throws {
        try await database.write([.clips]) { try $0.execute(sql: "DELETE FROM clip WHERE id = ?", arguments: [id]) }
        try FileManager.default.removeItemIfPresent(at: folder(of: id))
    }

    public func prune(copiedBefore date: Date?, keeping limit: Int) async throws {
        let old = """
            SELECT id FROM (SELECT id, copiedAt, row_number() OVER (ORDER BY copiedAt DESC, pk DESC) AS place FROM clip WHERE isPinned = 0)
            WHERE copiedAt < ? OR place > ?
            """
        let arguments: StatementArguments = [date?.stored ?? -.greatestFiniteMagnitude, max(limit, 0)]
        // Most of the time there is nothing to do, and a write would wake whoever watches.
        guard try await database.read({ try UUID.fetchOne($0, sql: old, arguments: arguments) }) != nil else { return }
        let gone = try await database.write([.clips]) { db in
            let gone = try UUID.fetchAll(db, sql: old, arguments: arguments)
            for id in gone { try db.execute(sql: "DELETE FROM clip WHERE id = ?", arguments: [id]) }
            return gone
        }
        for id in gone { try FileManager.default.removeItemIfPresent(at: folder(of: id)) }
    }

    /// Removes folders that no clip owns.
    @discardableResult
    func removeOrphanedFolders(olderThan age: TimeInterval) async throws -> Int {
        let folders = FileManager.default.items(in: database.clipsFolder, olderThan: age)
        guard !folders.isEmpty, database.damagedFiles.isEmpty else { return 0 }
        let known = try await database.read { Set(try UUID.fetchAll($0, sql: "SELECT id FROM clip").map(\.uuidString)) }
        let orphans = folders.filter { !known.contains($0.lastPathComponent.uppercased()) }
        for folder in orphans { try FileManager.default.removeItemIfPresent(at: folder) }
        return orphans.count
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .clips) }

    private func folder(of id: UUID) -> URL {
        database.clipsFolder.appending(path: id.uuidString.lowercased(), directoryHint: .isDirectory)
    }

    /// The same for things that a person would call the same: text counts by what it says, whatever its fonts.
    static func fingerprint(of clip: Clip, _ payload: ClipPayload) -> String {
        var hash = ContentHash()
        if clip.text.isEmpty {
            for item in payload.items { if let first = item.representations.first { hash.add(first.data) } }
        } else {
            hash.add(Data(clip.text.utf8))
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

    /// Writes the files. The folder is made only when there is one.
    init(_ payload: ClipPayload, isImage: Bool, in folder: URL) throws {
        items = try payload.items.enumerated().map { item, content in
            try content.representations.enumerated().map { place, representation in
                // The first picture has a fixed name, for the lists to find it.
                let isPreview = isImage && item == 0 && place == 0
                guard isPreview || representation.data.count > ClipStore.inlineLimit else {
                    return Part(type: representation.type, data: representation.data)
                }
                let name = isPreview ? ClipStore.imageName : "\(item)-\(place)"
                try NocthlyDatabase.makePrivateFolder(folder)
                try representation.data.write(to: folder.appending(path: name), options: .atomic)
                return Part(type: representation.type, file: name)
            }
        }
    }

    func payload(from folder: URL) throws -> ClipPayload {
        ClipPayload(items: try items.map { parts in
            ClipPayload.Item(representations: try parts.map { part in
                let data = try part.file.map { try Data(contentsOf: folder.appending(path: $0)) } ?? part.data ?? Data()
                return ClipPayload.Representation(type: part.type, data: data)
            })
        })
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
