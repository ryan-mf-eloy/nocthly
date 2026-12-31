import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Insights by kind. New ones slide in where they belong.
struct InsightList: View {
    let model: InsightsModel
    let meetingTitle: String
    /// Shown elsewhere, such as the card of the current call.
    var hidden: UUID?
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        let groups = InsightGroup.build(model.all, leavingOut: hidden)
        VStack(alignment: .leading, spacing: NTheme.Space.l) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 2) {
                    InsightGroupHeader(group: group)
                    ForEach(group.insights) { insight in
                        InsightRow(insight: insight, model: model, meetingTitle: meetingTitle, onMoment: onMoment)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .transition(.opacity)
            }
        }
        .nAnimation(.route, value: groups.map { $0.insights.map(\.id) })
    }
}

private struct InsightGroupHeader: View {
    let group: InsightGroup

    var body: some View {
        NSectionHeader(group.title) {
            Text("\(group.insights.count)").font(NTheme.Fonts.number(11, weight: .regular)).foregroundStyle(NTheme.textSecondary)
                .contentTransition(.numericText())
                .accessibilityHidden(true)
        }
    }
}

private struct InsightRow: View {
    let insight: MeetingInsight
    let model: InsightsModel
    let meetingTitle: String
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        switch insight.kind {
        case .actionItem: ActionItemRow(insight: insight, model: model, meetingTitle: meetingTitle, onMoment: onMoment)
        case .decision, .question, .fact: plain
        case .mention: mention
        }
    }

    private var plain: some View {
        HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.xs) {
            Text(insight.text).font(NTheme.Fonts.body).foregroundStyle(NTheme.textPrimary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            MinuteButton(time: insight.time) { onMoment(insight.time) }
        }
        .padding(.vertical, NTheme.Space.xs)
    }

    private var mention: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.xs) {
                Text(insight.text).font(NTheme.Fonts.body).foregroundStyle(NTheme.textPrimary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                MinuteButton(time: insight.time) { onMoment(insight.time) }
            }
            if let answer = insight.detail, !answer.isEmpty {
                Text(answer).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                SourceList(sources: insight.sources).padding(.top, 2)
            }
        }
        .padding(.vertical, NTheme.Space.xs)
    }
}

/// Where a suggested answer came from.
struct SourceList: View {
    let sources: [String]

    var body: some View {
        let items = AnswerSource.parse(sources)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: NTheme.Space.xs) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        ServiceIcon(id: item.serviceID, name: item.service, size: 16).accessibilityHidden(true)
                        Text(item.title).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Fonte: \(item.service), \(item.title)", "Source: \(item.service), \(item.title)"))
                }
            }
        }
    }
}

/// A task: tick it, or send it to Reminders with one click.
private struct ActionItemRow: View {
    let insight: MeetingInsight
    let model: InsightsModel
    let meetingTitle: String
    let onMoment: @MainActor (TimeInterval) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.s) {
            QuietButton(action: toggle) { _ in
                CheckBox(isOn: insight.isDone, size: 16).padding(.top, 1).padding(.trailing, 2)
            }
            .accessibilityLabel(insight.text)
            .accessibilityValue(insight.isDone ? L("Concluída", "Done") : L("Pendente", "To do"))
            .accessibilityAddTraits(.isToggle)
            VStack(alignment: .leading, spacing: 2) {
                Text(insight.text).font(NTheme.Fonts.body).lineSpacing(2)
                    .foregroundStyle(insight.isDone ? NTheme.textSecondary : NTheme.textPrimary)
                    .strikethrough(insight.isDone, color: NTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 2) {
                    if let owner = insight.owner, !owner.isEmpty {
                        Text(owner).font(NTheme.Fonts.caption).foregroundStyle(NTheme.textSecondary).lineLimit(1)
                            .padding(.trailing, 2)
                    }
                    MinuteButton(time: insight.time) { onMoment(insight.time) }
                        .padding(.leading, insight.owner?.isEmpty == false ? 0 : -5)
                }
            }
            Spacer(minLength: 0)
            reminder
        }
        .padding(.vertical, NTheme.Space.xs)
        .nAnimation(.control, value: insight.isDone)
    }

    @ViewBuilder
    private var reminder: some View {
        let isCreated = model.hasReminder(insight.id)
        NIconButton(
            isCreated ? "bell.fill" : "bell", label: isCreated ? L("Já está nos Lembretes", "Already in Reminders") : L("Criar lembrete", "Create reminder"),
            isLoading: model.remindersInProgress.contains(insight.id)
        ) {
            Task { await model.remind(insight, meetingTitle: meetingTitle) }
        }
        .disabled(isCreated)
        .opacity(insight.isDone && !isCreated ? 0 : 1)
        .padding(.top, -4)
    }

    private func toggle() {
        Task { await model.setDone(!insight.isDone, for: insight.id) }
    }
}
