import Foundation
import NocthlyCore

/// The vaults in Obsidian's own list, and the settings that the Local REST API plugin keeps inside each of them.
public struct ObsidianVaults: VaultFinding {
    static let plugin = "obsidian-local-rest-api"
    private let list: URL

    /// - Parameter folder: where Obsidian keeps its own files.
    public init(folder: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/obsidian")) { list = folder.appending(path: "obsidian.json") }

    private struct List: Decodable {
        struct Vault: Decodable {
            var path: String
            var ts: Double?
            var open: Bool?
        }

        var vaults: [String: Vault]
    }

    private struct Settings: Decodable {
        var port: Int?
        var apiKey: String?
        var enableSecureServer: Bool?
    }

    /// The open ones first, then the last used.
    @concurrent
    public func vaults() async -> [LocalVault] {
        guard let found = Self.read(List.self, at: list) else { return [] }
        return found.vaults.values
            .sorted { ($0.open == true ? 1 : 0, $0.ts ?? 0, $1.path) > ($1.open == true ? 1 : 0, $1.ts ?? 0, $0.path) }
            .map { LocalVault(id: $0.path, name: URL(filePath: $0.path).lastPathComponent) }
    }

    @concurrent
    public func access(to vault: LocalVault) async -> VaultAccess {
        let folder = URL(filePath: vault.id).appending(path: ".obsidian")
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) != nil else { return .unreadable }
        guard Self.read([String].self, at: folder.appending(path: "community-plugins.json"))?.contains(Self.plugin) == true,
              let settings = Self.read(Settings.self, at: folder.appending(path: "plugins/\(Self.plugin)/data.json")),
              settings.enableSecureServer != false, let key = settings.apiKey, !key.isEmpty
        else { return .noPlugin }
        let port = settings.port ?? 27124
        return (1...65535).contains(port) ? .ready(port: port, key: key) : .noPlugin
    }

    private static func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
