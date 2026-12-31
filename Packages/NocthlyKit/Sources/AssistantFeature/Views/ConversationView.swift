import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The conversation, and below it the field or the decision that is waiting.
struct ConversationView: View {
    let thread: AssistantThread
    let session: AssistantSession
    let attacher: ImageAttacher
    let onNew: @MainActor () -> Void
    let onToast: @MainActor (NToastItem) -> Void

    var body: some View {
        let approvals = session.approvals(for: thread.id)
        VStack(spacing: NTheme.Space.s) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Group {
                if let request = approvals.first {
                    ApprovalDock(request: request, count: approvals.count, session: session, thread: thread)
                        .id(request.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if thread.phase == .ready {
                    ComposerView(thread: thread, session: session, attacher: attacher).transition(.opacity)
                }
            }
            .padding(.horizontal, NTheme.Space.l)
            .padding(.bottom, NTheme.Space.l)
            // The conversation gives way to the field and to a decision.
            .layoutPriority(1)
        }
        .nAnimation(.route, value: approvals.first?.id)
        .task { await thread.follow() }
    }

    @ViewBuilder
    private var content: some View {
        switch thread.phase {
        case .loading:
            NSpinner(size: 18, color: NTheme.textSecondary)
        case .failed:
            NEmptyState(
                L("Não foi possível abrir esta conversa", "This conversation could not be opened"), symbol: "exclamationmark.triangle",
                actionTitle: L("Tentar de novo", "Try again")
            ) { Task { await thread.load() } }
        case .missing:
            NEmptyState(
                L("Esta conversa não existe mais", "This conversation no longer exists"), symbol: "bubble.left",
                actionTitle: L("Nova conversa", "New conversation"), action: onNew
            )
        case .ready where thread.turns.isEmpty:
            StartView(thread: thread, session: session)
        case .ready:
            TranscriptView(thread: thread, session: session, onToast: onToast)
        }
    }
}
