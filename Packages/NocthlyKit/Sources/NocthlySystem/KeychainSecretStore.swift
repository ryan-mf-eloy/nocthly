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

/// Generic passwords in the login keychain, one item per key. Backups and Migration Assistant copy it to other Macs.
/// The data protection keychain could prevent that, but it needs a provisioning profile, which these builds lack.
public struct KeychainSecretStore: SecretStore {
    private let service: String

    public init(service: String = "app.nocthly") { self.service = service }

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    public func secret(for key: String) throws -> String? {
        var query = query(key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: return (item as? Data).map { String(decoding: $0, as: UTF8.self) }
        case errSecItemNotFound: return nil
        default: throw KeychainError(status: status)
        }
    }

    public func setSecret(_ value: String?, for key: String) throws {
        guard let value else {
            let status = SecItemDelete(query(key) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let attributes: [CFString: Any] = [kSecValueData: Data(value.utf8)]
        let update = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError(status: update) }
        let add = SecItemAdd(query(key).merging(attributes) { _, new in new } as CFDictionary, nil)
        guard add == errSecSuccess else { throw KeychainError(status: add) }
    }
}
