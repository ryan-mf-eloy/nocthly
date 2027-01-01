import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The vaults of Obsidian on this Mac. A click connects one.
struct VaultList: View {
    let model: ConnectionsModel
    let setup: SetupModel
    let picker: VaultPicker

    var body: some View {
        VStack(spacing: NTheme.Space.m) {
            Text(L("Qual cofre?", "Which vault?")).nText(.heading, NTheme.textPrimary).accessibilityAddTraits(.isHeader)
            NScroll {
                VStack(spacing: 0) { ForEach(picker.vaults ?? []) { row($0) } }
            }
            .frame(height: min(CGFloat(picker.vaults?.count ?? 0), 4.5) * NTheme.Space.row)
            if let problem { Caution(problem).transition(.opacity) }
        }
        .frame(maxWidth: 440)
        .nAnimation(.control, value: picker.notice)
        .task { await picker.look() }
    }

    private func row(_ vault: LocalVault) -> some View {
        PlainRow { setup.connect(vault) } label: {
            Text(vault.name).nText(.label, NTheme.textPrimary).lineLimit(1).truncationMode(.middle)
        } controls: { isActive in
            if picker.reading == vault.id {
                NSpinner(size: 13, color: NTheme.textSecondary)
            } else if let notice = picker.notice, notice.vault == vault {
                help(notice)
            } else if picker.isConnected(vault) {
                NCheckmark(size: 12).accessibilityLabel(L("conectado", "connected"))
            } else {
                Text(L("Conectar", "Connect")).nText(.caption, NTheme.textPrimary).opacity(isActive ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func help(_ notice: VaultPicker.Notice) -> some View {
        switch notice {
        case .noPlugin(let vault):
            NButton(L("Instalar plugin", "Install plugin"), symbol: "arrow.up.right", size: .small) {
                if let page = Self.pluginPage(in: vault) { model.services.system.open(page) }
            }
        case .samePort(_, let free): CopyChip(text: String(free), system: model.services.system)
        case .unreadable: EmptyView()
        }
    }

    static func pluginPage(in vault: LocalVault) -> URL? {
        var page = URLComponents(string: "obsidian://show-plugin")
        page?.queryItems = [URLQueryItem(name: "id", value: "obsidian-local-rest-api"), URLQueryItem(name: "vault", value: vault.name)]
        return page?.url
    }

    private var problem: String? {
        switch picker.notice {
        case .noPlugin: L("Ative o plugin Local REST API neste cofre e clique nele de novo.", "Turn on the Local REST API plugin in this vault and click it again.")
        case .samePort(_, let free):
            L("Outro cofre já usa esta porta. Em Ajustes > Local REST API, troque por \(String(free)) e clique nele de novo.",
              "Another vault already uses this port. In Settings > Local REST API, change it to \(String(free)) and click it again.")
        case .unreadable: L("O Mac não deixou ler a pasta deste cofre. Use a chave.", "The Mac did not let this vault's folder be read. Use the key.")
        case nil: if case .failed(let message) = setup.phase { message } else { nil }
        }
    }
}
