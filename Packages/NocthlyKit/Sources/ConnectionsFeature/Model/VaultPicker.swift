import Foundation
import NocthlyCore
import Observation

/// The vaults of this Mac, each of which is a connection of its own: choosing one is all there is to do.
@Observable
final class VaultPicker {
    enum Notice: Equatable {
        case noPlugin(LocalVault)
        case unreadable(LocalVault)
        /// Another vault answers there. Only one of the two can be open at a time until one changes.
        case samePort(LocalVault, free: Int)

        var vault: LocalVault {
            switch self {
            case .noPlugin(let vault), .unreadable(let vault), .samePort(let vault, _): vault
            }
        }
    }

    /// What a vault that can be connected needs.
    struct Choice {
        var vault: LocalVault
        var port: Int
        var key: String
        /// The connection it has already.
        var connection: ConnectionConfig?
    }

    /// `nil` until they were looked for.
    private(set) var vaults: [LocalVault]?
    private(set) var notice: Notice?
    /// The one being read.
    private(set) var reading: LocalVault.ID?
    /// The person goes by the key instead.
    var isManual = false
    private let finder: any VaultFinding
    private let connected: [ConnectionConfig]

    init(_ finder: any VaultFinding, connected: [ConnectionConfig]) {
        self.finder = finder
        self.connected = connected
    }

    var isShown: Bool { !isManual && vaults?.isEmpty != true }

    func look() async { if vaults == nil { vaults = await finder.vaults() } }

    func isConnected(_ vault: LocalVault) -> Bool { connected.contains { $0.account == vault.name } }

    func choose(_ vault: LocalVault) async -> Choice? {
        guard reading == nil else { return nil }
        reading = vault.id
        notice = nil
        defer { reading = nil }
        switch await finder.access(to: vault) {
        case .noPlugin: notice = .noPlugin(vault)
        case .unreadable: notice = .unreadable(vault)
        case .ready(let port, let key):
            if let own = connected.first(where: { $0.account == vault.name }) { return Choice(vault: vault, port: port, key: key, connection: own) }
            guard let there = connected.first(where: { Self.port(of: $0) == port }) else { return Choice(vault: vault, port: port, key: key) }
            let others = await ports(besides: vault)
            // A connection from before vaults had names is of the only one that answers at its port.
            if there.account == nil, !others.contains(port) { return Choice(vault: vault, port: port, key: key, connection: there) }
            let taken = others.union(connected.compactMap(Self.port))
            notice = .samePort(vault, free: (27124...).first { !taken.contains($0) } ?? port)
        }
        return nil
    }

    private func ports(besides vault: LocalVault) async -> Set<Int> {
        var ports: Set<Int> = []
        for other in vaults ?? [] where other != vault {
            if case .ready(let port, _) = await finder.access(to: other) { ports.insert(port) }
        }
        return ports
    }

    private static func port(of config: ConnectionConfig) -> Int? {
        if case .http(let url) = config.transport { url.port } else { nil }
    }
}
