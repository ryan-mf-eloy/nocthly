import NocthlyCore
import NocthlyDesign
import SwiftUI

/// What stays and where the rest goes, in three short lists.
struct DataFlow: View {
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.l) {
            list(L("Fica neste Mac", "Stays on this Mac"), [
                transcriber == nil ? ("waveform", L("Áudio das reuniões", "Meeting audio")) : ("mic", L("O que você dita", "What you dictate")),
                ("clock.arrow.circlepath", L("Conversas e copiados", "Chats and clipboard")),
                ("key", L("Chaves", "Keys")),
            ])
            list(L("Vai para a sua IA", "Goes to your AI"), toAI)
            list(L("Vai para outros serviços", "Goes to other services"), toOthers)
        }
    }

    /// The service that turns the meetings into text, when it is not this Mac.
    private var transcriber: String? { model.settings.settings.meetings.engine.serviceName }

    private var toAI: [(symbol: String, words: String)] {
        let screens = model.settings.settings.meetings.capturesSharedScreen ? [("macwindow", L("Telas das reuniões", "Meeting screens"))] : []
        return [("text.bubble", L("Perguntas e contexto", "Questions and context")), ("text.quote", L("Texto das reuniões", "Meeting text"))] + screens
    }

    private var toOthers: [(symbol: String, words: String)] {
        var items = [("point.3.connected.trianglepath.dotted", L("Pedidos às conexões", "Requests to connections"))]
        if let transcriber { items.append(("waveform", L("Áudio, só à \(transcriber)", "Audio, only to \(transcriber)"))) }
        let drives = model.storage.drivesInUse
        if !drives.isEmpty {
            let names = drives.formatted(.list(type: .and).locale(AppLanguage.current.locale))
            items.append(("folder", L("Arquivos, só no \(names)", "Files, only to \(names)")))
        }
        let clipboard = model.settings.settings.clipboard
        if clipboard.isEnabled, clipboard.previewsLinks {
            items.append(("link", L("Visita ao site dos links copiados", "Visits to the sites of copied links")))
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
