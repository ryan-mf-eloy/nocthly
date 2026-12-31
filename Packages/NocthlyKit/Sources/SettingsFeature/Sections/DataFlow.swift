import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What stays and what leaves, in two short lists.
struct DataFlow: View {
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xl) {
            list(L("Fica neste Mac", "Stays on this Mac"), [
                ("waveform", L("Áudio das reuniões", "Meeting audio")),
                ("clock.arrow.circlepath", L("Conversas e copiados", "Chats and clipboard")),
                ("key", L("Chaves", "Keys")),
            ])
            list(L("Vai para a sua IA e as conexões", "Goes to your AI and connections"), leaving)
        }
    }

    private var leaving: [(symbol: String, words: String)] {
        let isWatching = model.settings.settings.meetings.capturesSharedScreen
        var items = [
            ("text.bubble", L("Perguntas e o que a resposta usa", "Questions and what answers need")),
            ("text.quote", isWatching
                ? L("Texto e telas das reuniões", "Meeting text and screens")
                : L("Texto das reuniões", "Meeting text")),
            ("point.3.connected.trianglepath.dotted", L("Pedidos às ferramentas", "Requests to tools")),
        ]
        let drives = model.storage.drivesInUse
        if !drives.isEmpty {
            let names = drives.formatted(.list(type: .and).locale(AppLanguage.current.locale))
            items.append(("folder", L("Arquivos, só no \(names)", "Files, only to \(names)")))
        }
        return items
    }

    private func list(_ title: String, _ items: [(symbol: String, words: String)]) -> some View {
        VStack(alignment: .leading, spacing: NTheme.Space.s) {
            Text(title).nText(.caption, NTheme.textSecondary).accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.symbol) { item in
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                    Image(systemName: item.symbol).font(NTheme.Fonts.symbol(11)).foregroundStyle(NTheme.textSecondary)
                        .frame(width: 18).accessibilityHidden(true)
                    Text(item.words).nText(.body, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
