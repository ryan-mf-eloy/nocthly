import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Past conversations, by day.
struct HistoryView: View {
    @Bindable var model: HistoryModel
    let session: AssistantSession
    let onClose: @MainActor () -> Void
    let onNew: @MainActor () -> Void
    let onOpen: @MainActor (UUID) -> Void
    let onDelete: @MainActor (Conversation) -> Void
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        VStack(spacing: NTheme.Space.s) {
            if let request = session.approvals.first { waiting(request).padding(.horizontal, NTheme.Space.inset) }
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

    /// The decision is in the conversation.
    private func waiting(_ request: ApprovalRequest) -> some View {
        NRow(ApprovalText.question(for: request), action: onClose) {
            let service = session.fresh.catalog.service(of: request)
            ServiceIcon(id: service.iconID, name: service.name, size: 16)
        } trailing: {
            Text(L("Esperando você", "Waiting for you")).foregroundStyle(NTheme.warning)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            LateSpinner()
        case .failed:
            NEmptyState(
                L("Não foi possível abrir as conversas", "The conversations could not be opened"), symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await model.load() } }
        case .loaded where model.isEmpty:
            NEmptyState(
                L("Nenhuma conversa ainda", "No conversations yet"), symbol: "bubble.left",
                actionTitle: L("Nova conversa", "New conversation"), action: onNew
            )
        case .loaded where model.groups.isEmpty:
            NEmptyState(L("Nenhuma conversa com esse título", "No conversation with that title"), symbol: "magnifyingglass")
        case .loaded:
            list
        }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            NScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.groups) { group in
                        NSectionHeader(group.title).padding(.top, group.id == model.groups.first?.id ? 0 : NTheme.Space.m)
                        ForEach(group.conversations) { conversation in
                            row(conversation).id(conversation.id)
                        }
                    }
                }
                .padding(.horizontal, NTheme.Space.inset)
                .padding(.bottom, NTheme.Space.l)
                .nAnimation(.control, value: model.groups)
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
        } else {
            HistoryRow(
                conversation: conversation, time: model.time(of: conversation), isSelected: model.selection == conversation.id,
                isRunning: session.isRunning(conversation.id), isUnread: session.unread.contains(conversation.id),
                onOpen: { onOpen(conversation.id) }, onRename: { beginRenaming(conversation) }, onDelete: { onDelete(conversation) }
            )
        }
    }

    /// The field is there to be written in at once.
    private func beginRenaming(_ conversation: Conversation) {
        model.beginRenaming(conversation)
        session.notch.write(in: session.notch.state.route)
    }

    private func escape() {
        guard model.renaming != nil else { return onClose() }
        model.cancelRenaming()
        session.notch.returnKeyboard()
    }

    private func rename() {
        session.notch.returnKeyboard()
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
            EmptyView()
        } trailing: {
            HStack(spacing: NTheme.Space.s) {
                if isRunning {
                    NSpinner(size: 11, color: NTheme.accentText).accessibilityLabel(L("Respondendo", "Answering"))
                } else if isUnread {
                    NStatusDot(NTheme.accent, label: L("Resposta nova", "New answer"))
                }
                Text(time)
            }
        } actions: {
            NIconButton("pencil", label: L("Renomear \(title)", "Rename \(title)"), action: onRename)
            NIconButton("trash", label: L("Apagar \(title)", "Delete \(title)"), action: onDelete)
        }
        .accessibilityAction(named: L("Renomear", "Rename"), onRename)
        .accessibilityAction(named: L("Apagar", "Delete"), onDelete)
    }

    private var title: String { conversation.title.isEmpty ? L("Nova conversa", "New conversation") : conversation.title }
}
