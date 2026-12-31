import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The one decision that is waiting: what would happen, drawn like the service draws it, and everything that goes.
struct ApprovalDock: View {
    let request: ApprovalRequest
    /// How many are waiting, this one included.
    let count: Int
    let session: AssistantSession
    let thread: AssistantThread
    /// Return is ignored at first: the person may be finishing a sentence when this comes up.
    @State private var isArmed = false
    @State private var contentHeight: CGFloat = 0
    @FocusState private var isFocused: Bool
    @Environment(\.nHasKeyboard) private var hasKeyboard

    private static let tallestContent: CGFloat = 190
    private static let arming = Duration.milliseconds(700)

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NDivider()
            header
            content
            buttons
        }
        .padding(.horizontal, NTheme.Space.inset)
        .padding(.bottom, NTheme.Space.l)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.return) {
            guard hasKeyboard else { return .ignored }
            if isArmed { answer(isDestructive ? .deny : .allowOnce) }
            return .handled
        }
        .onExitCommand { if hasKeyboard { answer(.deny) } }
        .task {
            AccessibilityNotification.Announcement(ApprovalText.question(for: request)).post()
            // Someone who was writing keeps the decision out of the way of the keyboard until they click.
            if thread.draft.isEmpty { isFocused = true }
            try? await Task.sleep(for: Self.arming)
            isArmed = !Task.isCancelled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Pedido de aprovação", "Approval request"))
    }

    private var isDestructive: Bool { request.tool.access == .destructive }
    private var service: ToolService { thread.catalog.service(of: request) }

    private var header: some View {
        HStack(spacing: NTheme.Space.s) {
            ServiceIcon(id: service.iconID, name: service.name, size: 18).accessibilityHidden(true)
            Text(ApprovalText.question(for: request))
                .nText(.title, NTheme.textPrimary)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            if let origin { Text(origin).nText(.caption, NTheme.textSecondary).lineLimit(1) }
            Spacer(minLength: 0)
            if count > 1 { Text(L("1 de \(count)", "1 of \(count)")).nText(.caption, NTheme.textTertiary).fixedSize() }
        }
    }

    // MARK: What goes

    private var preview: ActionPreview? {
        ActionPreview(
            serviceID: service.iconID, serviceName: service.name, toolName: toolName, arguments: request.call.arguments
        )
    }

    /// As the service names it.
    private var toolName: String {
        if case .connection(_, let name) = request.tool.origin { name } else { request.tool.name }
    }

    /// Whatever the drawing and the question do not show is listed. The person decides from what they see here.
    @ViewBuilder private var content: some View {
        let preview = preview, fields = ApprovalText.fields(of: request, undrawn: preview?.missingKeys)
        if preview != nil || !fields.isEmpty {
            NScroll {
                VStack(alignment: .leading, spacing: NTheme.Space.m) {
                    if let preview { preview }
                    if !fields.isEmpty { FieldList(fields: fields) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(contentHeight, Self.tallestContent))
        }
    }

    /// Where it acts, or who asked when it was not the conversation above.
    private var origin: String? {
        guard let other = session.thread(waitingFor: request) else {
            return thread.isRunning ? destination : L("Pedido por um app conectado", "Asked by a connected app")
        }
        guard other.id != thread.id else { return destination }
        return other.title.isEmpty ? L("De outra conversa", "From another conversation") : L("Da conversa “\(other.title)”", "From “\(other.title)”")
    }

    /// The question or the mark already tells which connected service it is.
    private var destination: String? { request.tool.origin == .native ? request.destination : nil }

    // MARK: Answers

    private var buttons: some View {
        HStack(spacing: NTheme.Space.s) {
            if isDestructive {
                Text(L("Não dá para desfazer", "This cannot be undone")).nText(.caption, NTheme.danger)
            } else {
                NMenu(icon: "ellipsis", label: L("Mais opções", "More options"), items: [
                    NMenuItem(L("Sempre permitir", "Always allow"), symbol: "checkmark.shield", detail: L("Não pergunta mais por esta ação", "Stops asking for this action")) {
                        answer(.allowAlways)
                    },
                ], alignment: .leading)
                .padding(.leading, -6)
            }
            Spacer(minLength: 0)
            if hasKeyboard { NShortcutHint(isDestructive ? "↵" : "esc").transition(.opacity) }
            NButton(L("Agora não", "Not now"), kind: isDestructive ? .primary : .ghost) { answer(.deny) }
            if hasKeyboard, !isDestructive { NShortcutHint("↵").transition(.opacity) }
            NButton(ApprovalText.verb(for: request), kind: isDestructive ? .danger : .primary) { answer(.allowOnce) }
                .keyboardShortcut(isDestructive ? nil : KeyboardShortcut(.return, modifiers: .command))
        }
    }

    private func answer(_ decision: ApprovalDecision) {
        session.answer(request, decision)
        // Decided: the keys go back to the app in front, unless there is a sentence to finish.
        if thread.draft.isEmpty { session.notch.returnKeyboard() }
    }
}
