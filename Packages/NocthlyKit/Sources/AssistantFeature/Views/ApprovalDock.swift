import Accessibility
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// The one decision that is waiting: what would happen, where, and with which data.
struct ApprovalDock: View {
    let request: ApprovalRequest
    /// How many are waiting, this one included.
    let count: Int
    let session: AssistantSession
    let thread: AssistantThread
    /// Return is ignored at first: the person may be finishing a sentence when this comes up.
    @State private var isArmed = false
    @State private var fieldsHeight: CGFloat = 0
    @FocusState private var isFocused: Bool

    private static let tallestFields: CGFloat = 148
    private static let arming = Duration.milliseconds(700)

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            header
            let fields = ToolText.fields(of: request.call.arguments, schema: request.tool.inputSchema)
            if !fields.isEmpty {
                NScroll {
                    FieldList(fields: fields).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldsHeight = $0 }
                }
                .frame(height: min(fieldsHeight, Self.tallestFields))
            }
            if isDestructive {
                Label(L("Não dá para desfazer.", "This cannot be undone."), systemImage: "exclamationmark.triangle.fill")
                    .font(NTheme.Fonts.caption)
                    .foregroundStyle(NTheme.danger)
            }
            buttons
        }
        .padding(NTheme.Space.l)
        .background(isDestructive ? NTheme.danger.opacity(0.1) : NTheme.surface, in: shape)
        .overlay { shape.strokeBorder((isDestructive ? NTheme.danger : NTheme.warning).opacity(0.45)) }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.return) {
            guard isArmed else { return .handled }
            answer(isDestructive ? .deny : .allowOnce)
            return .handled
        }
        .onExitCommand { answer(.deny) }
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

    private var header: some View {
        HStack(spacing: NTheme.Space.m) {
            let service = thread.catalog.service(of: request)
            ServiceIcon(id: service.iconID, name: service.name, size: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ApprovalText.question(for: request))
                    .font(NTheme.Fonts.headline)
                    .foregroundStyle(NTheme.textPrimary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                if let origin {
                    Text(origin).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if count > 1 { NTag(L("1 de \(count)", "1 of \(count)")) }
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

    /// The question already names a connected service.
    private var destination: String? { request.tool.origin == .native ? request.destination : nil }

    private var buttons: some View {
        HStack(spacing: NTheme.Space.s) {
            if !isDestructive {
                NButton(L("Permitir sempre", "Always allow"), kind: .ghost) { answer(.allowAlways) }
                    .accessibilityHint(L("Não pergunta de novo para esta ação", "Does not ask again for this action"))
            }
            Spacer(minLength: 0)
            NButton(L("Negar", "Deny"), kind: isDestructive ? .primary : .secondary) { answer(.deny) }
                .nTooltip("Esc")
            NButton(L("Permitir", "Allow once"), kind: isDestructive ? .danger : .primary) { answer(.allowOnce) }
                .keyboardShortcut(isDestructive ? nil : KeyboardShortcut(.return, modifiers: .command))
        }
    }

    private func answer(_ decision: ApprovalDecision) { session.answer(request, decision) }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NTheme.Radius.card, style: .continuous) }
}
