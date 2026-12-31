import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What stays and what leaves, in two short lists.
struct DataFlow: View {
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xl) {
            list(L("Fica neste Mac", "Stays on this Mac"), [
                transcriber == nil ? ("waveform", L("Áudio das reuniões", "Meeting audio")) : ("mic", L("O que você dita", "What you dictate")),
                ("clock.arrow.circlepath", L("Conversas e copiados", "Chats and clipboard")),
                ("key", L("Chaves", "Keys")),
            ])
            list(L("Sai deste Mac", "Leaves this Mac"), leaving)
        }
    }

    /// The service that turns the meetings into text, when it is not this Mac.
    private var transcriber: String? { model.settings.settings.meetings.engine.serviceName }

    private var leaving: [(symbol: String, words: String)] {
        let isWatching = model.settings.settings.meetings.capturesSharedScreen
        var items = [
            ("text.bubble", L("Perguntas e o que a resposta usa, para a sua IA", "Questions and what answers need, to your AI")),
            ("text.quote", isWatching
                ? L("Texto e telas das reuniões, para a sua IA", "Meeting text and screens, to your AI")
                : L("Texto das reuniões, para a sua IA", "Meeting text, to your AI")),
            ("point.3.connected.trianglepath.dotted", L("Pedidos às ferramentas, para as suas conexões", "Requests to tools, to your connections")),
        ]
        if let transcriber {
            items.append(("waveform", L("Áudio das reuniões, só para a \(transcriber)", "Meeting audio, only to \(transcriber)")))
        }
        let drives = model.storage.drivesInUse
        if !drives.isEmpty {
            let names = drives.formatted(.list(type: .and).locale(AppLanguage.current.locale))
            items.append(("folder", L("Arquivos, só no \(names)", "Files, only to \(names)")))
        }
        let clipboard = model.settings.settings.clipboard
        if clipboard.isEnabled, clipboard.previewsLinks {
            items.append(("link", L("Uma visita ao site de cada link copiado que aparece na tela", "A visit to the site of each copied link that is on screen")))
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
