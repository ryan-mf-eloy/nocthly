import Foundation
import NocthlyCore
@testable import NocthlyMCP
import Testing

struct ObsidianVaultsTests {
    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func readsEachVaultOfThisMac() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func path(_ name: String) -> String { root.appending(path: name).path(percentEncoded: false) }
        try write(
            #"{"vaults":{"a":{"path":"\#(path("Work"))","ts":1},"b":{"path":"\#(path("Home"))","ts":2},"c":{"path":"\#(path("Gone"))","ts":0,"open":true}}}"#,
            to: root.appending(path: "obsidian/obsidian.json")
        )
        let plugin = ObsidianVaults.plugin
        try write("[\"\(plugin)\"]", to: root.appending(path: "Work/.obsidian/community-plugins.json"))
        try write(#"{"port":27125,"apiKey":"secret","crypto":{"cert":"x"}}"#, to: root.appending(path: "Work/.obsidian/plugins/\(plugin)/data.json"))
        // There, but turned off.
        try write("[]", to: root.appending(path: "Home/.obsidian/community-plugins.json"))
        try write(#"{"apiKey":"other"}"#, to: root.appending(path: "Home/.obsidian/plugins/\(plugin)/data.json"))

        let finder = ObsidianVaults(folder: root.appending(path: "obsidian"))
        let vaults = await finder.vaults()
        #expect(vaults.map(\.name) == ["Gone", "Home", "Work"])
        #expect(await finder.access(to: vaults[0]) == .unreadable)
        #expect(await finder.access(to: vaults[1]) == .noPlugin)
        #expect(await finder.access(to: vaults[2]) == .ready(port: 27125, key: "secret"))
        #expect(await ObsidianVaults(folder: root).vaults().isEmpty)
    }

    @Test func anotherPortIsStillObsidianAndAnotherPlaceIsNot() throws {
        func config(_ address: String) throws -> ConnectionConfig {
            ConnectionConfig(name: "Obsidian", catalogID: "obsidian", transport: .http(url: try #require(URL(string: address))), auth: .none)
        }
        #expect(ConnectionCatalog.isTrusted(try config("https://127.0.0.1:27131/mcp/")))
        for address in ["https://127.0.0.1/mcp/", "http://127.0.0.1:27131/mcp/", "https://127.0.0.1:27131/other", "https://a@127.0.0.1:27131/mcp/", "https://notes.test:27124/mcp/"] {
            #expect(!ConnectionCatalog.isTrusted(try config(address)), "\(address)")
        }
    }
}
