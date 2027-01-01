import NocthlyCore

/// Three vaults: the second answers at the port of the first, and the third has no plugin.
nonisolated struct SampleVaults: VaultFinding {
    static var list: [LocalVault] {
        [
            LocalVault(id: "/v/1", name: L("Pessoal", "Personal")), LocalVault(id: "/v/2", name: L("Trabalho", "Work")),
            LocalVault(id: "/v/3", name: L("Pesquisa", "Research")),
        ]
    }

    /// Where the second one answers.
    var port = 27124

    func vaults() async -> [LocalVault] { Self.list }

    func access(to vault: LocalVault) async -> VaultAccess {
        switch vault.id {
        case "/v/1": .ready(port: 27124, key: String(repeating: "0a", count: 32))
        case "/v/2": .ready(port: port, key: String(repeating: "1b", count: 32))
        default: .noPlugin
        }
    }
}
