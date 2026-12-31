import Foundation
import GRDB
import NocthlyCore

public struct CalendarAccountStore: CalendarAccountsRepository {
    private let database: NocthlyDatabase

    public init(database: NocthlyDatabase) { self.database = database }

    public func accounts() async throws -> [SavedCalendarAccount] {
        try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT id, route, name FROM calendar_account ORDER BY pk").compactMap { row in
                // One of a newer version of the app stays in the file.
                CalendarAccount.Route(rawValue: row["route"]).map { SavedCalendarAccount(id: row["id"], route: $0, name: row["name"]) }
            }
        }
    }

    public func save(_ account: SavedCalendarAccount) async throws {
        try await database.write([]) { db in
            try db.execute(sql: """
                INSERT INTO calendar_account (id, route, name, createdAt) VALUES (?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET route = excluded.route, name = excluded.name
                """, arguments: [account.id, account.route.rawValue, account.name, Date.now.stored])
        }
    }

    public func delete(id: UUID) async throws {
        try await database.write([]) { try $0.execute(sql: "DELETE FROM calendar_account WHERE id = ?", arguments: [id]) }
    }
}
