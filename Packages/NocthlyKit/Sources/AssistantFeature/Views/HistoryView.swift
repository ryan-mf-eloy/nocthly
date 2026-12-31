import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Past conversations, in place of the current one so neither has to be narrow.
struct HistoryView: View {
    @Bindable var model: HistoryModel
    let session: AssistantSession
    let onClose: @MainActor () -> Void
    let onOpen: @MainActor (UUID) -> Void
    let onDelete: @MainActor (Conversation) -> Void
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            NSearchField(
                L("Buscar pelo título", "Search by title"), text: $model.query, autofocus: true,
                onMove: { model.moveSelection(by: $0) }, onSubmit: { if let id = model.selection { onOpen(id) } }
            )
            .padding(.horizontal, NTheme.Space.xl)
            if let request = session.approvals.first {
                NBanner(
                    ApprovalText.question(for: request), message: L("Esperando sua resposta", "Waiting for your answer"), kind: .warning,
                    actionTitle: L("Revisar", "Review"), action: onClose
                )
                .padding(.horizontal, NTheme.Space.xl)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, NTheme.Space.xs)
        .onKeyPress(.escape) {
            escape()
            return .handled
        }
        .onExitCommand { escape() }
        .task { await model.follow() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            NSpinner(size: 18, color: NTheme.textSecondary)
        case .failed:
            NEmptyState(
                L("Não foi possível abrir as conversas", "The conversations could not be opened"), symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.load() } }
        case .loaded where model.isEmpty:
            NEmptyState(L("Nenhuma conversa ainda", "No conversations yet"), message: L("As suas ficam guardadas aqui.", "Yours will be kept here."))
        case .loaded where model.groups.isEmpty:
            NEmptyState(L("Nenhuma conversa com esse título", "No conversation with that title"), symbol: "magnifyingglass")
        case .loaded:
            list
        }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            NScroll {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.groups) { group in
                        NSectionHeader(group.title)
                            .padding(.horizontal, NTheme.Space.m)
                            .padding(.top, NTheme.Space.s)
                        ForEach(group.conversations) { conversation in
                            row(conversation).id(conversation.id)
                        }
                    }
                }
                .padding(.horizontal, NTheme.Space.m)
                .padding(.bottom, NTheme.Space.l)
            }
            .onChange(of: model.selection) { _, selection in
                if let selection { scroller.scrollTo(selection) }
            }
        }
    }

    @ViewBuilder
    private func row(_ conversation: Conversation) -> some View {
        if model.renaming == conversation.id {
            NTextField(L("Título", "Title"), text: $model.newTitle, autofocus: true, onSubmit: rename)
                .padding(.horizontal, NTheme.Space.xs)
        } else {
            HistoryRow(
                conversation: conversation, time: model.time(of: conversation), isSelected: model.selection == conversation.id,
                isRunning: session.isRunning(conversation.id), isUnread: session.unread.contains(conversation.id),
                onOpen: { onOpen(conversation.id) }, onRename: { model.beginRenaming(conversation) }, onDelete: { onDelete(conversation) }
            )
        }
    }

    private func escape() {
        if model.renaming == nil { onClose() } else { model.cancelRenaming() }
    }

    private func rename() {
        Task { do { try await model.finishRenaming() } catch { onFailure(error) } }
    }
}

private struct HistoryRow: View {
    let conversation: Conversation
    let time: String
    let isSelected: Bool
    let isRunning: Bool
    let isUnread: Bool
    let onOpen: @MainActor () -> Void
    let onRename: @MainActor () -> Void
    let onDelete: @MainActor () -> Void

    var body: some View {
        NRow(title, isSelected: isSelected, action: onOpen) {
            Group {
                if isRunning {
                    NSpinner(size: 12, color: NTheme.accentText)
                } else {
                    Circle().fill(isUnread ? NTheme.accent : .clear).frame(width: 7, height: 7)
                }
            }
            .frame(width: 14)
            .accessibilityLabel(isRunning ? L("Respondendo", "Answering") : L("Resposta nova", "New answer"))
            .accessibilityHidden(!isRunning && !isUnread)
        } trailing: {
            Text(time)
        } actions: {
            NIconButton("pencil", label: L("Renomear \(title)", "Rename \(title)"), action: onRename)
            NIconButton("trash", label: L("Apagar \(title)", "Delete \(title)"), action: onDelete)
        }
        .accessibilityAction(named: L("Renomear", "Rename"), onRename)
        .accessibilityAction(named: L("Apagar", "Delete"), onDelete)
    }

    private var title: String { conversation.title.isEmpty ? L("Nova conversa", "New conversation") : conversation.title }
}
