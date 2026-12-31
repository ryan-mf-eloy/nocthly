import Foundation
import GRDB

/// What a note and its file last agreed on.
struct MirrorEntry: Sendable {
    var noteID: UUID
    /// Relative to the mirror folder.
    var path: String
    /// The name derived from the title when the app last named the file. A file called something else was renamed by the person.
    var baseName: String
    /// Of the body both sides had.
    var fingerprint: Int64
    /// Created by this app, so it may be removed with its note.
    var isOurs: Bool
    /// Images this app copied next to the file.
    var copies: [String] = []
}

extension MirrorEntry {
    init(row: Row) throws {
        self.init(
            noteID: row["noteID"], path: row["path"], baseName: row["baseName"], fingerprint: row["fingerprint"],
            isOurs: row["isOurs"], copies: try JSONColumn.decode(from: row["copies"])
        )
    }

    func save(to db: Database, folder: String) throws {
        try db.execute(sql: """
            INSERT INTO mirrored_note (folder, noteID, path, baseName, fingerprint, isOurs, copies) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (folder, noteID) DO UPDATE SET
                path = excluded.path, baseName = excluded.baseName, fingerprint = excluded.fingerprint,
                isOurs = excluded.isOurs, copies = excluded.copies
            """, arguments: [folder, noteID, path, baseName, fingerprint, isOurs, try JSONColumn.encode(copies)])
    }
}
