import Foundation
import NocthlyCore
import Security

public struct KeychainError: LocalizedError {
    public let status: OSStatus
    public var errorDescription: String? {
        switch status {
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled:
            L("O Mac não liberou as Chaves. Desbloqueie-as e tente de novo.", "The Mac did not unlock the Keychain. Unlock it and try again.")
        default:
            L("As Chaves do Mac deram um erro (código \(status)).", "The Mac's Keychain returned an error (code \(status)).")
        }
    }
}

/// Generic passwords in the login keychain. Backups and Migration Assistant copy it to other Macs.
/// The data protection keychain could prevent that, but it needs a provisioning profile, which these builds lack.
public struct KeychainDrawer: SecretDrawer {
    private let service: String

    public init(service: String = "app.nocthly") { self.service = service }

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    public func names() throws -> [String] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll,
        ]
        var items: CFTypeRef?
        let status = quietly { SecItemCopyMatching(query as CFDictionary, &items) }
        switch status {
        case errSecSuccess: return (items as? [[String: Any]] ?? []).compactMap { $0[kSecAttrAccount as String] as? String }
        case errSecItemNotFound: return []
        default: throw KeychainError(status: status)
        }
    }

    public func read(_ name: String, mayAsk: Bool) throws -> String? {
        var query = query(name)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = mayAsk ? SecItemCopyMatching(query as CFDictionary, &item) : quietly { SecItemCopyMatching(query as CFDictionary, &item) }
        switch status {
        case errSecSuccess: return (item as? Data).map { String(decoding: $0, as: UTF8.self) }
        case errSecItemNotFound: return nil
        case errSecInteractionNotAllowed, errSecInteractionRequired, errSecAuthFailed, errSecUserCanceled: throw SecretsClosed()
        default: throw KeychainError(status: status)
        }
    }

    public func write(_ text: String, to name: String) throws {
        let attributes: [CFString: Any] = [kSecValueData: Data(text.utf8)]
        let status = quietly {
            let update = SecItemUpdate(query(name) as CFDictionary, attributes as CFDictionary)
            guard update == errSecItemNotFound else { return update }
            return SecItemAdd(query(name).merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func remove(_ name: String) throws {
        let status = quietly { SecItemDelete(query(name) as CFDictionary) }
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    /// Without the windows of the Mac: what would need one fails at once. The login keychain has no other way to say it than
    /// this switch of the whole process. Only the vault uses it, and never while it lets the Mac ask.
    private func quietly(_ work: () -> OSStatus) -> OSStatus {
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        return work()
    }
}
