import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Something that came out of the meeting, in a line: a task to tick, a decision, a question that was left open.
struct FindingRow: View {
    let insight: MeetingInsight
    let model: InsightsModel
    let meetingTitle: String
    let people: TranscriptPeople
    let onMoment: @MainActor (TimeInterval) -> Void
    @State private var isHovered = false
    @FocusState private var hasFocus: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            mark
            QuietButton { onMoment(insight.time) } label: { _ in text }
                .accessibilityHint(L("Mostra o momento na transcrição", "Shows the moment in the transcript"))
            if let owner = insight.owner, !owner.isEmpty {
                // The same initial as beside what they said.
                NAvatar(name: isMine(owner) ? people.me : owner, side: 16, isMe: isMine(owner), colors: people.colors)
                    .padding(.leading, NTheme.Space.s).padding(.top, 6).nTooltip(owner)
            }
        }
        .overlay(alignment: .topTrailing) { if isHovered || hasFocus { tools.transition(.opacity) } }
        // The marks line up with the titles, and still have room to be hit.
        .padding(.leading, FindingGrid.outdent)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .focused($hasFocus)
        .nAnimation(.press, value: isHovered)
        .nAnimation(.control, value: insight.isDone)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("Remover da lista", "Remove from the list")) { Task { await model.dismiss(insight) } }
    }

    private var text: some View {
        Text(insight.text)
            .nText(.body, insight.isDone ? NTheme.textTertiary : NTheme.textPrimary)
            .strikethrough(insight.isDone, color: NTheme.textTertiary)
            .lineSpacing(2).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var mark: some View {
        switch insight.kind {
        case .actionItem:
            QuietButton(cornerRadius: NTheme.minimumTarget / 2) { Task { await model.setDone(!insight.isDone, for: insight.id) } } label: { isHovered in
                TaskMark(isDone: insight.isDone, isHovered: isHovered)
            }
            .accessibilityLabel(insight.text)
            .accessibilityValue(insight.isDone ? L("Concluída", "Done") : L("Pendente", "To do"))
            .accessibilityAddTraits(.isToggle)
        case .decision: symbol("checkmark", L("Decisão", "Decision"), NTheme.accentText)
        case .question: symbol("questionmark", L("Pergunta em aberto", "Open question"), NTheme.warning)
        case .fact, .mention: symbol("number", L("Fato", "Fact"), NTheme.textSecondary)
        }
    }

    private func symbol(_ name: String, _ label: String, _ color: Color) -> some View {
        Image(systemName: name).font(NTheme.Fonts.symbol(11, weight: .medium)).foregroundStyle(color)
            .frame(width: FindingGrid.mark, height: NTheme.minimumTarget)
            .accessibilityLabel(label)
    }

    private var tools: some View {
        HStack(spacing: 0) {
            if insight.kind == .actionItem, !insight.isDone || model.hasReminder(insight.id) { reminder }
            NIconButton("xmark", label: L("Remover da lista", "Remove from the list")) { Task { await model.dismiss(insight) } }
        }
        .padding(.leading, NTheme.Space.xl)
        // The words go under the buttons and fade there.
        .background { LinearGradient(colors: [NTheme.panel.opacity(0), NTheme.panel, NTheme.panel], startPoint: .leading, endPoint: .trailing) }
    }

    private var reminder: some View {
        let isCreated = model.hasReminder(insight.id)
        return NIconButton(
            isCreated ? "bell.fill" : "bell", label: isCreated ? L("Já está nos Lembretes", "Already in Reminders") : L("Criar lembrete", "Create reminder"),
            isLoading: model.remindersInProgress.contains(insight.id)
        ) {
            Task { await model.remind(insight, meetingTitle: meetingTitle) }
        }
        .disabled(isCreated)
    }

    private func isMine(_ owner: String) -> Bool { [people.me.lowercased(), "você", "you"].contains(owner.lowercased()) }
}

private nonisolated enum FindingGrid {
    static let mark = NTheme.minimumTarget
    static let outdent: CGFloat = -6
}

/// A dashed circle that closes and gets its tick.
private struct TaskMark: View {
    let isDone: Bool
    let isHovered: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(NTheme.textPrimary.opacity(isHovered ? 0.9 : 0.5), style: StrokeStyle(lineWidth: 1.25, dash: isDone || isHovered ? [] : [2.4, 2.2]))
                .opacity(isDone ? 0 : 1)
            Circle().fill(NTheme.textPrimary).scaleEffect(isDone ? 1 : 0.2).opacity(isDone ? 1 : 0)
            if isDone { NCheckmark(size: 10, color: NTheme.textOnLight) }
        }
        .frame(width: 15, height: 15)
        .frame(width: FindingGrid.mark, height: NTheme.minimumTarget)
    }
}

/// Findings one below the other. New ones come in at the top.
struct FindingList: View {
    let findings: [MeetingInsight]
    let model: InsightsModel
    let meetingTitle: String
    let people: TranscriptPeople
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(findings) { insight in
                FindingRow(insight: insight, model: model, meetingTitle: meetingTitle, people: people, onMoment: onMoment)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .nAnimation(.route, value: findings.map(\.id))
    }
}
