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
    /// Nothing is allowed at first: the person may be finishing a sentence, or about to click the button to stop, which
    /// was where the one that allows is now.
    @State private var isArmed = false
    @State private var contentHeight: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var hasMoreBelow = false
    /// The note that would change, by its name.
    @State private var noteTitle: String?
    @FocusState private var isFocused: Bool
    @Environment(\.nHasKeyboard) private var hasKeyboard
    @Environment(\.nocthlyReduceMotion) private var reduceMotion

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
            AccessibilityNotification.Announcement([question, request.account].compactMap(\.self).joined(separator: " ")).post()
            // Someone who was writing keeps the decision out of the way of the keyboard until they click.
            if thread.draft.isEmpty { isFocused = true }
            try? await Task.sleep(for: Self.arming)
            isArmed = !Task.isCancelled
        }
        .task {
            guard let id = ApprovalText.note(changedBy: request) else { return }
            noteTitle = try? await session.services.notes.note(id: id)?.title
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Pedido de aprovação", "Approval request"))
    }

    /// Of the action of a widget that asks for it, which knows what it is doing by more than the name of a tool.
    /// The action the person confirmed. What one asks before that is a question like any other.
    private var draft: WidgetActionDraft? {
        session.thread(waitingFor: request)?.widgetAction(waitingFor: request).flatMap { $0.isConfirmed ? $0 : nil }
    }

    private var question: String { draft.map { $0.sentence + "?" } ?? ApprovalText.question(for: request) }

    private var isDestructive: Bool { request.tool.access == .destructive }
    private var service: ToolService { thread.catalog.service(of: request) }

    private var header: some View {
        HStack(spacing: NTheme.Space.s) {
            // The drawing below begins with it.
            if preview == nil { ServiceIcon(id: service.iconID, name: service.name, size: 18).accessibilityHidden(true) }
            Text(question)
                .nText(.title, NTheme.textPrimary)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            if preview == nil, let account = request.account {
                Text(account).nText(.caption, NTheme.textSecondary).lineLimit(1).truncationMode(.middle)
            }
            if let origin { Text(origin).nText(.caption, NTheme.textSecondary).lineLimit(1) }
            Spacer(minLength: 0)
            if count > 1 { Text(L("1 de \(count)", "1 of \(count)")).nText(.caption, NTheme.textTertiary).fixedSize() }
        }
    }

    // MARK: What goes

    private var preview: ActionPreview? {
        ActionPreview(
            serviceID: service.iconID, serviceName: service.name, account: request.account, toolName: toolName,
            arguments: request.call.arguments
        )
    }

    /// As the service names it.
    private var toolName: String {
        if case .connection(_, let name) = request.tool.origin { name } else { request.tool.name }
    }

    /// Of an action of a widget the app put the arguments together, and says them as the widget did.
    private func fields(besides preview: ActionPreview?) -> [ToolText.Field] {
        if preview == nil, let draft { return draft.details.map { ToolText.Field(key: "", label: "", value: $0) } }
        return ApprovalText.fields(of: request, undrawn: preview?.missingKeys, noteTitle: noteTitle)
    }

    /// Whatever the drawing and the question do not show is listed. The person decides from what they see here.
    @ViewBuilder private var content: some View {
        let preview = preview, fields = fields(besides: preview)
        if preview != nil || !fields.isEmpty {
            NScroll(position: $position) {
                VStack(alignment: .leading, spacing: NTheme.Space.m) {
                    if let preview { preview }
                    if !fields.isEmpty { FieldList(fields: fields) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(contentHeight, Self.tallestContent))
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.contentOffset.y - $0.containerSize.height > 8 } action: { _, new in
                hasMoreBelow = new
            }
            // The edge alone would not tell: what is cut there can be a blank line.
            .overlay(alignment: .bottom) {
                if contentHeight > Self.tallestContent, hasMoreBelow {
                    NButton(L("Ver o resto", "See the rest"), symbol: "arrow.down", size: .small) {
                        withAnimation(NMotion.route.animation(reduced: reduceMotion)) { position.scrollTo(edge: .bottom) }
                    }
                    .background(NTheme.surfaceRaised, in: Capsule())
                    .transition(.opacity)
                }
            }
            .nAnimation(.control, value: hasMoreBelow)
        }
    }

    /// Who asked, when it was not the conversation above.
    private var origin: String? {
        guard let other = session.thread(waitingFor: request) else {
            return thread.isRunning ? nil : L("Pedido por um app conectado", "Asked by a connected app")
        }
        guard other.id != thread.id else { return nil }
        return other.title.isEmpty ? L("De outra conversa", "From another conversation") : L("Da conversa “\(other.title)”", "From “\(other.title)”")
    }

    // MARK: Answers

    private var buttons: some View {
        HStack(spacing: NTheme.Space.s) {
            if isDestructive {
                // The service says it of all that its tool does. Of this one thing more is known.
                if draft?.canBeUndone != true { Text(L("Não dá para desfazer", "This cannot be undone")).nText(.caption, NTheme.danger) }
            } else {
                NMenu(icon: "ellipsis", label: L("Mais opções", "More options"), items: [
                    NMenuItem(always.title, symbol: "checkmark.shield", detail: always.detail) {
                        answer(.allowAlways)
                    },
                ], alignment: .leading)
                .padding(.leading, -6)
            }
            Spacer(minLength: 0)
            if takesKeys { NShortcutHint(isDestructive ? "↵" : "esc").transition(.opacity) }
            NButton(L("Agora não", "Not now"), kind: isDestructive ? .primary : .ghost) { answer(.deny) }
            if takesKeys, !isDestructive { NShortcutHint("↵").transition(.opacity) }
            NButton(draft?.confirmation ?? ApprovalText.verb(for: request), kind: isDestructive ? .danger : .primary) { answer(.allowOnce) }
                .keyboardShortcut(isDestructive ? nil : KeyboardShortcut(.return, modifiers: .command))
        }
    }

    private var always: (title: String, detail: String) {
        MemoryText(request).map { _ in MemoryText.always }
            ?? (L("Sempre permitir", "Always allow"), L("Não pergunta mais por esta ação", "Stops asking for this action"))
    }

    /// Someone who was writing has the keys in the sentence, not here.
    private var takesKeys: Bool { hasKeyboard && thread.draft.isEmpty }

    private func answer(_ decision: ApprovalDecision) {
        guard isArmed || decision == .deny else { return }
        session.answer(request, decision)
        // Decided: the keys go back to the app in front, unless there is a sentence to finish.
        if thread.draft.isEmpty { session.notch.returnKeyboard() }
    }
}
