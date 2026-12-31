import NocthlyCore
import SwiftUI

/// What an action will look like once it is done, drawn like the service draws it: the message in its channel, the
/// event in the day, the issue with its state. For approvals.
public struct ActionPreview: View {
    /// Arguments that the drawing does not show whole. Whoever uses it lists them: the person decides from what they
    /// see.
    public let missingKeys: [String]
    private let draft: ActionDraft
    private let serviceID: String?
    private let serviceName: String
    private let account: String?

    /// - Parameters:
    ///   - account: which of the accounts of the service, when there is more than one.
    ///   - toolName: as the service names it, e.g. "chat_postMessage".
    ///   - arguments: what the assistant wants to send.
    /// - Returns: `nil` when the action has no drawing of its own.
    public init?(serviceID: String?, serviceName: String, account: String? = nil, toolName: String, arguments: JSONValue) {
        guard let draft = ActionDraft(serviceID: serviceID, toolName: toolName, arguments: arguments) else { return nil }
        self.draft = draft
        self.serviceID = serviceID
        self.serviceName = serviceName
        self.account = account
        missingKeys = draft.missingKeys
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NServiceHead(
                id: serviceID, name: serviceName, account: account, place: draft.isDraft ? L("rascunho", "draft") : nil, target: draft.target
            )
            switch draft.content {
            case .message(let text): DraftMessage(text: text, isSquare: serviceID == "slack")
            case .mail(let mail): DraftMail(mail: mail)
            case .event(let event): DraftEvent(event: event)
            case .issue(let issue): DraftIssue(issue: issue, serviceID: serviceID)
            case .page(let page): DraftPage(page: page)
            case .reminder(let reminder): DraftReminder(reminder: reminder)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Nothing here opens: it does not exist yet, and its addresses were not chosen by the person.
        .environment(\.openURL, OpenURLAction { _ in .discarded })
        .tint(NTheme.accentText)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Como vai ficar", "How it will look"))
    }
}

// Nothing below cuts a value: whatever is longer than fits here was cut, and listed, by the draft.

private struct DraftMessage: View {
    let text: String
    let isSquare: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: isSquare ? 24 * 0.28 : 12, style: .continuous)
                .fill(NTheme.textPrimary)
                .frame(width: 24, height: 24)
                .overlay { FaceView().foregroundStyle(NTheme.textOnLight).frame(height: 12) }
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Você", "You")).nText(.label, NTheme.textPrimary)
                Text(ChatText.attributed(text, people: [])).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct DraftMail: View {
    let mail: ActionDraft.Mail

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: NTheme.Space.m, verticalSpacing: 4) {
                ForEach(Array(mail.recipients.enumerated()), id: \.offset) { _, line in
                    GridRow(alignment: .firstTextBaseline) {
                        Text(line.label).nText(.caption, NTheme.textTertiary)
                        Text(line.value).nText(.label, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let subject = mail.subject { DraftTitle(subject) }
            if let text = mail.text { DraftText(text) }
        }
    }
}

private struct DraftEvent: View {
    let event: ActionDraft.Event
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        let colors = PeopleColors(event.people)
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            NEventLine([proposal]) { _ in }
            VStack(alignment: .leading, spacing: 3) {
                DraftTitle(event.title ?? L("Sem título", "Untitled"))
                Text(when(format)).nText(.body, NTheme.textPrimary.opacity(0.8)).monospacedDigit()
            }
            if !event.people.isEmpty || event.place != nil || event.hasCall {
                Wrap {
                    ForEach(Array(event.people.enumerated()), id: \.offset) { _, person in DraftPerson(name: person, colors: colors) }
                    if let place = event.place { DraftFact(place) { FactSymbol("mappin") } }
                    if event.hasCall { DraftFact("Google Meet") { ServiceIcon(id: "google-meet", name: "Google Meet", size: 14) } }
                }
            }
            if let text = event.text { DraftText(text) }
        }
    }

    private var proposal: NEvent {
        NEvent(
            id: "draft", title: event.title ?? L("Sem título", "Untitled"), start: event.start,
            end: event.end.flatMap { $0 > event.start ? $0 : nil } ?? event.start.addingTimeInterval(event.isAllDay ? 86_400 : 1800),
            isAllDay: event.isAllDay, kind: .proposed
        )
    }

    private func when(_ format: WidgetFormat) -> String {
        let hours = event.isAllDay ? L("dia inteiro", "all day") : event.end.map { format.hours(from: event.start, to: $0) } ?? format.clock(event.start)
        return "\(format.wholeDay(event.start)), \(hours)"
    }
}

private struct DraftIssue: View {
    let issue: ActionDraft.Issue
    let serviceID: String?
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        let state = WidgetModel.Issue(state: guessedState, isPullRequest: issue.isPullRequest)
        let colors = PeopleColors(issue.people)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                StateMark(issue: state, serviceID: serviceID)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    .accessibilityHidden(true)
                DraftTitle(issue.title)
                if let key = issue.key { Text(key).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize() }
            }
            if hasFacts {
                Wrap {
                    if let state = issue.state { DraftFact(state) { StateMark(issue: .init(state: guessedState), serviceID: serviceID) } }
                    if let priority = issue.priority { DraftFact(IssueStyle.priority(priority)) { PriorityBars(level: priority) } }
                    if let priority = issue.priorityName { DraftFact(L("Prioridade \(priority)", "Priority \(priority)")) { FactSymbol("flag") } }
                    if let kind = issue.kind { DraftFact(kind) { FactSymbol("tag") } }
                    if let branches = issue.branches { DraftFact(branches) { FactSymbol("arrow.triangle.branch") } }
                    ForEach(Array(issue.people.enumerated()), id: \.offset) { _, person in DraftPerson(name: person, colors: colors) }
                    if let due = issue.due { DraftFact(due.text(format)) { FactSymbol("calendar") } }
                    ForEach(Array(issue.labels.enumerated()), id: \.offset) { _, label in
                        DraftFact(label) { Circle().fill(LabelDots.color(of: .init(label))).frame(width: 7, height: 7) }
                    }
                }
            }
            if let text = issue.text { DraftMarkdown(text: text) }
        }
    }

    private var hasFacts: Bool {
        issue.state != nil || issue.priority != nil || issue.priorityName != nil || issue.kind != nil || issue.branches != nil
            || issue.due != nil || !issue.people.isEmpty || !issue.labels.isEmpty
    }

    private var guessedState: WidgetModel.Issue.State {
        if issue.isPullRequest { return .open }
        return issue.state.flatMap(WidgetModel.Issue.State.init(naming:)) ?? .todo
    }
}

private struct DraftPage: View {
    let page: ActionDraft.Page

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if page.title != nil || page.emoji != nil {
                HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                    if let emoji = page.emoji { Text(emoji).font(NTheme.Fonts.symbol(17)) }
                    if let title = page.title { DraftTitle(title) }
                }
            }
            if let text = page.text { DraftMarkdown(text: text) }
        }
    }
}

private struct DraftReminder: View {
    let reminder: ActionDraft.Reminder
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.m) {
            Circle().strokeBorder(NTheme.textSecondary, lineWidth: 1.5).frame(width: 17, height: 17).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                DraftTitle(reminder.title)
                if let due = reminder.due {
                    Text(due.text(WidgetFormat(now: fixedNow ?? Date()))).nText(.body, NTheme.textPrimary.opacity(0.8)).monospacedDigit()
                }
                if let text = reminder.text { DraftText(text) }
            }
        }
    }
}

// MARK: - Pieces

private struct DraftTitle: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
    }
}

/// As it is written, with addresses in sight.
private struct DraftText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(MarkdownStyle.attributed(WidgetFormat.plain(text), .reading))
            .foregroundStyle(NTheme.textPrimary.opacity(0.9))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// `MarkdownView` brings its own way to open addresses, so it needs its own no.
private struct DraftMarkdown: View {
    let text: String

    var body: some View { MarkdownView(text, onOpen: { _ in }) }
}

/// Like `Fact`, on as many lines as it takes.
private struct DraftFact<Mark: View>: View {
    private let text: String
    private let mark: Mark

    init(_ text: String, @ViewBuilder mark: () -> Mark) {
        self.text = text
        self.mark = mark()
    }

    var body: some View {
        HStack(spacing: 6) {
            mark.accessibilityHidden(true)
            Text(text).nText(.body, NTheme.textPrimary.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 20)
        .accessibilityElement(children: .combine)
    }
}

private struct DraftPerson: View {
    let name: String
    let colors: PeopleColors

    var body: some View { DraftFact(name) { NAvatar(name: name, side: 18, colors: colors) } }
}

extension ActionDraft.Due {
    func text(_ format: WidgetFormat) -> String {
        switch self {
        case .moment(let date, let hasTime): hasTime ? "\(format.wholeDay(date)), \(format.clock(date))" : format.wholeDay(date)
        case .words(let text): text
        }
    }
}
