import Foundation
import GRDB
import NocthlyCore

public struct CaptureStore: CapturesRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    /// Most recent first.
    public func captures(limit: Int) async throws -> [CaptureItem] {
        try await database.read { db in
            try Row.fetchAll(
                db, sql: "SELECT * FROM capture ORDER BY createdAt DESC, pk DESC LIMIT ?", arguments: [max(limit, 0)]
            ).map(CaptureItem.init(row:))
        }
    }

    public func save(_ item: CaptureItem) async throws {
        try await database.write([.captures]) { db in
            try db.execute(sql: """
                INSERT INTO capture (id, kind, path, createdAt, pixelWidth, pixelHeight, duration, recognizedText)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                    kind = excluded.kind, path = excluded.path, createdAt = excluded.createdAt,
                    pixelWidth = excluded.pixelWidth, pixelHeight = excluded.pixelHeight,
                    duration = excluded.duration, recognizedText = excluded.recognizedText
                """, arguments: [
                    item.id, item.kind.rawValue, item.fileURL.path, item.createdAt.stored,
                    item.pixelWidth, item.pixelHeight, item.duration, item.recognizedText,
                ])
        }
    }

    public func delete(id: UUID, deletingFile: Bool) async throws {
        if deletingFile {
            let path = try await database.read { try String.fetchOne($0, sql: "SELECT path FROM capture WHERE id = ?", arguments: [id]) }
            if let path { try FileManager.default.removeItemIfPresent(at: URL(fileURLWithPath: path)) }
        }
        try await database.write([.captures]) { try $0.execute(sql: "DELETE FROM capture WHERE id = ?", arguments: [id]) }
    }

    public func changes() -> AsyncStream<Void> { database.changes(in: .captures) }
}

private extension CaptureItem {
    init(row: Row) throws {
        self.init(
            id: row["id"], kind: try .init(stored: row["kind"]), fileURL: URL(fileURLWithPath: row["path"]),
            createdAt: Date(stored: row["createdAt"]), pixelWidth: row["pixelWidth"], pixelHeight: row["pixelHeight"],
            duration: row["duration"], recognizedText: row["recognizedText"]
        )
    }
}
