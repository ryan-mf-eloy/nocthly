import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The tools that stopped asking because the person said "always" in a conversation.
struct AllowedToolsPage: View {
    let model: ConnectionsModel
    @State private var cursor: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Sempre permitidas", "Always allowed"))
                    .font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                Text(L("Estas ferramentas rodam sem perguntar, porque você escolheu isso em uma conversa.",
                       "These tools run without asking, because you chose so in a conversation."))
                    .font(NTheme.Fonts.body).foregroundStyle(NTheme.textSecondary)
            }
            .padding(.top, NTheme.Space.l)
            if model.allowedTools.isEmpty {
                NEmptyState(
                    L("Nenhuma por enquanto", "None for now"),
                    message: L("O assistente pergunta antes de cada mudança.", "The assistant asks before every change."),
                    symbol: "checkmark.shield"
                )
                .takesKeys()
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var names: CursorMap<String> { CursorMap([.init(items: model.allowedTools.map(\.id))]) }

    private var list: some View {
        CursorScroll(cursor) {
            VStack(spacing: 2) {
                ForEach(model.allowedTools) { tool in
                    NRow(
                        tool.title, subtitle: tool.connection?.name ?? L("Nocthly ou conexão removida", "Nocthly or a removed connection"),
                        isSelected: cursor == tool.id,
                        leading: {
                            if let connection = tool.connection {
                                ServiceIcon(id: model.service(of: connection)?.id, name: connection.name, size: 28).accessibilityHidden(true)
                            } else {
                                ServiceIcon(id: nil, name: tool.title, size: 28).accessibilityHidden(true)
                            }
                        },
                        trailing: {
                            NButton(L("Voltar a perguntar", "Ask again"), size: .small) { model.stopAllowing(tool.id) }
                        }
                    )
                    .id(tool.id)
                }
            }
            .padding(.bottom, NTheme.Space.xxl)
        }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            cursor = names.next(from: cursor, press.key == .upArrow ? .up : .down)
            return .handled
        }
        .onKeyPress(keys: [.return, .delete], phases: .down) { _ in
            guard let name = cursor else { return .ignored }
            let next = names.next(from: name, .down)
            cursor = next == name ? names.next(from: name, .up) : next
            model.stopAllowing(name)
            return .handled
        }
        .nAnimation(.control, value: model.allowedTools.map(\.id))
    }
}
