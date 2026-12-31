import Foundation
import GRDB
import NocthlyCore
import Testing
@testable import NocthlyStore

struct CaptureStoreTests {
    @Test func savesOrdersAndForgets() async throws {
        let folder = try TemporaryFolder()
        let store = try CaptureStore(database: .inMemory(folder: folder.url))
        try folder.write("a", to: "Captura 1 #1.png")
        try folder.write("b", to: "b.mov")
        var image = CaptureItem(kind: .screenshot, fileURL: URL(fileURLWithPath: folder.url.path + "/Captura 1 #1.png"), createdAt: .day(1), pixelWidth: 10, pixelHeight: 20)
        let video = CaptureItem(kind: .recording, fileURL: URL(fileURLWithPath: folder.url.path + "/b.mov"), createdAt: .day(2), pixelWidth: 1, pixelHeight: 2, duration: 3.5)
        try await store.save(image)
        try await store.save(video)
        image.recognizedText = "texto"
        try await store.save(image)
        #expect(try await store.captures(limit: 5) == [video, image])

        let changes = store.changes()
        try await store.delete(id: video.id, deletingFile: false)
        #expect(await receivesChange(changes))
        #expect(folder.exists("b.mov"))
        try await store.delete(id: image.id, deletingFile: true)
        #expect(!folder.exists("Captura 1 #1.png"))
        #expect(try await store.captures(limit: 5).isEmpty)

        // Already deleted by hand.
        try FileManager.default.removeItem(at: video.fileURL)
        try await store.save(video)
        try await store.delete(id: video.id, deletingFile: true)
        #expect(try await store.captures(limit: 5).isEmpty)
    }
}

struct ConnectionStoreTests {
    @Test func savesEveryKind() async throws {
        let store = try ConnectionStore(database: .inMemory())
        let url = try #require(URL(string: "https://mcp.notion.com/mcp?a=1"))
        var all = [
            ConnectionConfig(name: "Notion", catalogID: "notion", transport: .http(url: url), auth: .oauth, policies: ["search": .allow, "delete": .block]),
            ConnectionConfig(name: "Local", transport: .stdio(command: "npx", arguments: ["-y", "x"], environment: ["A": "1"]), isEnabled: false),
            ConnectionConfig(name: "Própria", transport: .http(url: url), auth: .oauthClient(clientID: "c", scopes: ["r"])),
            ConnectionConfig(name: "Token", transport: .http(url: url), auth: .header(name: "X-Key", prefix: "")),
        ]
        for connection in all { try await store.save(connection) }
        #expect(try await store.connections() == all)

        all[0].name = "Notion (trabalho)"
        all[0].account = "Estúdio"
        all[0].toolKey = "a1"
        try await store.save(all[0])
        #expect(try await store.connections() == all)
        try await store.delete(id: all[1].id)
        #expect(try await store.connections().map(\.name) == ["Notion (trabalho)", "Própria", "Token"])
    }

    /// The next account must not get the names of one that is gone.
    @Test func aToolKeyStaysUsedAfterItsConnection() async throws {
        let database = try NocthlyDatabase.inMemory(), store = ConnectionStore(database: database)
        var connection = ConnectionConfig(
            name: "Gmail", account: "ana@acme.test", toolKey: "gmail", transport: .stdio(command: "x", arguments: [], environment: [:])
        )
        try await store.save(connection)
        connection.toolKey = "gmail-2"
        try await store.save(connection)
        #expect(try await store.connections() == [connection])
        try await store.delete(id: connection.id)
        #expect(try await store.connections().isEmpty)
        #expect(try await store.usedToolKeys() == ["gmail", "gmail-2"])
        try await DataEraser(database: database).erase(.everything)
        #expect(try await store.usedToolKeys().isEmpty)
    }
}

struct CalendarAccountStoreTests {
    @Test func keepsTheAccountsInTheOrderTheyCame() async throws {
        let database = try NocthlyDatabase.inMemory(), store = CalendarAccountStore(database: database)
        var all = [
            SavedCalendarAccount(route: .outlook, name: "luiza@example.com"), SavedCalendarAccount(route: .outlook, name: "marina@example.com"),
        ]
        for account in all { try await store.save(account) }
        #expect(try await store.accounts() == all)
        all[0].name = "luiza.prado@example.com"
        try await store.save(all[0])
        #expect(try await store.accounts() == all)

        // Written by a version that knows another service.
        try await database.write([]) {
            try $0.execute(sql: "INSERT INTO calendar_account (id, route, name, createdAt) VALUES (?, 'other', 'x', 0)", arguments: [UUID()])
        }
        #expect(try await store.accounts() == all)
        try await store.delete(id: all[0].id)
        #expect(try await store.accounts() == [all[1]])
    }
}
