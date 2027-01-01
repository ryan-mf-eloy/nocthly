import Foundation

/// A vault of Obsidian on this Mac.
public struct LocalVault: Hashable, Identifiable, Sendable {
    /// Its folder.
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// What the plugin of a vault says about how to reach it.
public enum VaultAccess: Hashable, Sendable {
    case ready(port: Int, key: String)
    /// The plugin is not there, or it is off.
    case noPlugin
    /// The folder is gone, or the Mac does not let it be read.
    case unreadable
}

/// Finds the vaults by what Obsidian keeps on this Mac. Nothing is read before the person gets to the page that shows them,
/// and the key of a vault only after they choose one.
public protocol VaultFinding: Sendable {
    func vaults() async -> [LocalVault]
    func access(to vault: LocalVault) async -> VaultAccess
}
