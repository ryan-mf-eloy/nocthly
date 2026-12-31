import Foundation
import NocthlyCore
import ServiceManagement

public enum LoginItem {
    public static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    public static func setEnabled(_ enabled: Bool) throws {
        let item = SMAppService.mainApp
        guard enabled else {
            // Turned off by the person in System Settings, it is still registered.
            guard item.status == .enabled || item.status == .requiresApproval else { return }
            do { try item.unregister() } catch { throw LoginItemError.refused }
            return
        }
        guard item.status != .enabled else { return }
        do { try item.register() } catch {
            guard item.status == .requiresApproval else { throw LoginItemError.refused }
        }
        // Only the person can turn it back on.
        if item.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            throw LoginItemError.needsApproval
        }
    }
}

public enum LoginItemError: LocalizedError {
    case needsApproval
    /// The reason of macOS comes in the language of the Mac, so it is not shown.
    case refused
    public var errorDescription: String? {
        switch self {
        case .needsApproval:
            L("ligue o Nocthly em Ajustes do Sistema > Geral > Itens de Início e tente de novo.", "turn on Nocthly in System Settings > General > Login Items and try again.")
        case .refused:
            L("mude em Ajustes do Sistema > Geral > Itens de Início.", "change it in System Settings > General > Login Items.")
        }
    }
}
