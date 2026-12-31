import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The conversation, and below a hairline the place to write or the decision that is waiting.
struct ConversationView: View {
    let thread: AssistantThread
    let session: AssistantSession
    var opensPicker = false
    var showsDrop = false
    let onNew: @MainActor () -> Void
    let onFailure: @MainActor (any Error) -> Void

    var body: some View {
        let approvals = session.approvals(for: thread.id)
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Group {
                if let request = approvals.first {
                    ApprovalDock(request: request, count: approvals.count, session: session, thread: thread)
                        .id(request.id)
                        .transition(.opacity.combined(with: .offset(y: 12)))
                } else if thread.phase == .ready {
                    ComposerView(thread: thread, session: session, opensPicker: opensPicker, onFailure: onFailure)
                        .transition(.opacity)
                }
            }
            // The conversation gives way to the field and to a decision.
            .layoutPriority(1)
        }
        .nFileDrop(showsTarget: showsDrop) { if thread.phase == .ready { session.attacher.add($0, to: thread) } }
        .environment(\.widgetProject, thread.projectID)
        .environment(\.widgetDesk, thread.widgets)
        .nAnimation(.route, value: approvals.first?.id)
        .task { await thread.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch thread.phase {
        case .loading:
            LateSpinner()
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
        case .ready where thread.isEmpty:
            StartView(thread: thread, session: session)
        case .ready:
            TranscriptView(thread: thread, session: session, onFailure: onFailure)
        }
    }
}
