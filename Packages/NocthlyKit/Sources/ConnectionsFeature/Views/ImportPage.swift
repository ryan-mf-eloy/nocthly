import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Bringing servers from the configuration of another app: paste, then choose.
struct ImportPage: View {
    @Bindable var model: ConnectionsModel
    let review: ImportReview?

    var body: some View {
        Group {
            if let review {
                ImportReviewList(model: model, review: review).transition(.opacity)
            } else {
                paste.transition(.opacity)
            }
        }
        .nAnimation(.route, value: review == nil)
    }

    private var paste: some View {
        HStack(alignment: .top, spacing: NTheme.Space.xxxl) {
            VStack(alignment: .leading, spacing: NTheme.Space.m) {
                Text(L("Cole a configuração", "Paste the configuration"))
                    .font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
                NTextArea(#"{ "mcpServers": { … } }"#, text: $model.importText, lines: 10...13, autofocus: true)
                    .accessibilityLabel(L("Configuração em JSON", "Configuration in JSON"))
                if let failure = model.importFailure {
                    Text(failure).font(NTheme.Fonts.caption).foregroundStyle(NTheme.danger).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer(minLength: 0)
                    NButton(L("Continuar", "Continue"), kind: .primary) { model.readImport() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .nTooltip("⌘↩")
                        .disabled(model.importText.allSatisfy(\.isWhitespace))
                }
            }
            SideNote(
                L("De outro app", "From another app"),
                L("Serve o texto com mcpServers que o Claude, o Cursor e outros apps usam. Você escolhe o que trazer antes de salvar.",
                  "It takes the mcpServers text that Claude, Cursor and other apps use. You choose what to bring before saving."),
                symbol: "curlybraces"
            )
            .frame(width: 188)
            .padding(.top, NTheme.Space.xxxl)
        }
        .padding(.top, NTheme.Space.l)
    }
}

private struct ImportReviewList: View {
    let model: ConnectionsModel
    let review: ImportReview
    @State private var cursor: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            Text(title).font(NTheme.Fonts.title).foregroundStyle(NTheme.textPrimary).accessibilityAddTraits(.isHeader)
            CursorScroll(cursor) {
                VStack(alignment: .leading, spacing: NTheme.Space.l) {
                    VStack(spacing: 2) {
                        ForEach(Array(review.items.enumerated()), id: \.element.id) { index, item in
                            ImportRow(item: item, isSelected: cursor == item.id) { model.importReview?.toggle(item.id) }
                                .id(item.id)
                                .staggeredAppear(index: index)
                        }
                    }
                    if !review.problems.isEmpty {
                        NBanner(
                            L("Ficou de fora", "Left out"), message: review.problems.map(revealed).joined(separator: "\n"), kind: .warning
                        )
                        .padding(.horizontal, .rowInset)
                    }
                }
                .padding(.bottom, NTheme.Space.l)
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                cursor = CursorMap([.init(items: review.items.map(\.id))]).next(from: cursor, press.key == .upArrow ? .up : .down)
                return .handled
            }
            .onKeyPress(keys: [.return, .space], phases: .down) { press in
                guard let cursor, press.modifiers.isEmpty else { return .ignored }
                model.importReview?.toggle(cursor)
                return .handled
            }
            if let failure = model.importFailure {
                NBanner(L("Não deu para salvar", "Could not save"), message: failure, kind: .danger)
            }
            footer
        }
        .padding(.top, NTheme.Space.l)
    }

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            NButton(buttonTitle, kind: .primary, isLoading: model.isSaving) { model.submitImport() }
                .disabled(review.chosen.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .nTooltip("⌘↩")
        }
        .padding(.bottom, NTheme.Space.xl)
    }

    private var title: String {
        switch review.items.count {
        case 0: L("Nada para trazer", "Nothing to bring")
        case 1: L("1 servidor encontrado", "1 server found")
        case let count: L("\(count) servidores encontrados", "\(count) servers found")
        }
    }

    private var buttonTitle: String {
        let count = review.chosen.count
        return count > 1 ? L("Adicionar \(count)", "Add \(count)") : L("Adicionar", "Add")
    }
}

private struct ImportRow: View {
    let item: ImportReview.Item
    let isSelected: Bool
    let onToggle: @MainActor () -> Void

    var body: some View {
        NRow(
            revealed(item.connection.config.name), subtitle: ConnectionWords.destination(item.connection.config.transport),
            isSelected: isSelected, action: onToggle,
            leading: {
                HStack(spacing: NTheme.Space.m) {
                    Image(systemName: item.isChosen ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(item.isChosen ? NTheme.accent : NTheme.textTertiary)
                        .contentTransition(.symbolEffect(.replace))
                    ServiceIcon(id: item.connection.config.catalogID, name: item.connection.config.name, size: 28)
                }
                .accessibilityHidden(true)
            },
            trailing: {
                HStack(spacing: NTheme.Space.s) {
                    if item.isKnown { NTag(L("Já conectado", "Already connected")) }
                    if item.connection.config.transport.commandLine != nil {
                        NTag(L("Roda neste Mac", "Runs on this Mac"), symbol: "terminal", color: NTheme.warning)
                    }
                }
            }
        )
        .accessibilityValue(item.isChosen ? L("Escolhido", "Chosen") : L("Fora", "Left out"))
    }
}
