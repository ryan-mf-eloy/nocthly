import NocthlyCore

extension SecretsDesk {
    /// The Mac wants to ask the person first.
    public static var closed: SecretsDesk { SecretsDesk(SecretVault(ClosedDrawer()), isClosed: true) }
}

private struct ClosedDrawer: SecretDrawer {
    func names() -> [String] { ["vault.1"] }
    func read(_ name: String, mayAsk: Bool) throws -> String? { throw SecretsClosed() }
    func write(_ text: String, to name: String) throws { throw SecretsClosed() }
    func remove(_ name: String) throws { throw SecretsClosed() }
}
