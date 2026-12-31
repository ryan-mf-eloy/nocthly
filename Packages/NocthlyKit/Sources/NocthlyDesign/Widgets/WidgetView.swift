import NocthlyCore
import SwiftUI

/// What a service answered, drawn the way that kind of thing is best seen. It lies on the panel like the text around
/// it: the service's mark beside its name, then the content.
public struct WidgetView: View {
    private let original: WidgetModel
    private let id: String
    private let date: Date?
    private let onOpen: (URL) -> Void
    @Environment(\.widgetDesk) private var desk
    @Environment(\.widgetAppView) private var appView
    @Environment(\.nFixedNow) private var fixedNow

    /// - Parameters:
    ///   - id: tells it from the others on the screen, which may show the same thing.
    ///   - date: when the service answered. What was done before shows on it already.
    ///   - onOpen: a click on an item, a link or the name of the service. Only web and mail addresses arrive here.
    public init(widget: WidgetModel, id: String = "", date: Date? = nil, onOpen: @escaping (URL) -> Void) {
        original = widget
        self.id = id
        self.date = date
        self.onOpen = onOpen
    }

    /// With what was done from here since the service answered.
    private var widget: WidgetModel { desk.map { original.after($0.deeds, since: date) } ?? original }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            NServiceHead(id: widget.serviceID, name: widget.serviceName, account: widget.account, place: place, action: headAction)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            open(url)
            return .handled
        })
        .environment(\.nWidgetSource, WidgetSource(
            card: id, connectionID: original.connectionID, serviceID: original.serviceID, name: ServiceName.localized(original.serviceName, id: original.serviceID), account: original.account,
            date: date
        ))
        .tint(NTheme.accentText)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(widget.serviceName): \(widget.title)")
    }

    private var format: WidgetFormat { WidgetFormat(now: fixedNow ?? Date()) }

    /// Rows bring their own space above them.
    private var spacing: CGFloat {
        if showsAbout || widget.figure != nil { return NTheme.Space.m }
        return if case .list = widget.content { NTheme.Space.xs } else { NTheme.Space.m }
    }

    private var place: String? {
        if let place = widget.place { return place }
        // The thing itself is named below.
        if showsAbout || (widget.figure != nil && widget.figure?.label == widget.title) { return nil }
        guard case .events(let events) = widget.content else { return widget.title == widget.serviceName ? nil : widget.title }
        let days = days(of: all(events))
        guard let first = days.first else { return widget.title }
        if days.count == 1 { return format.heading(ofDay: first.date) }
        return first.date >= format.calendar.startOfDay(for: format.now) ? L("próximos dias", "coming days") : nil
    }

    /// In a chat it is only what an answer goes to.
    private var showsAbout: Bool {
        if case .thread(let rows) = widget.content, !rows.allSatisfy({ $0.mail != nil }) { return false }
        return widget.about != nil
    }

    private func all(_ events: [CalendarEvent]) -> [NEvent] { events.map(NEvent.init) + (widget.freeTimes ?? []).map(NEvent.free) }

    private func days(of events: [NEvent]) -> [DayLinesLayout.Day] {
        DayLinesLayout(events, now: format.now, calendar: format.calendar).days
    }

    private var headAction: (@MainActor () -> Void)? {
        guard let url = widget.openURL ?? widget.about?.url, LinkPolicy.allows(url) else { return nil }
        return { onOpen(url) }
    }

    @ViewBuilder
    private var content: some View {
        if let figure = widget.figure, figure.value != nil || figure.points.count > 1 {
            FigureView(figure: figure)
        } else {
            switch widget.content {
            case .list(let rows): if rows.isEmpty { empty } else { list(rows) }
            case .table(let columns, let rows): if rows.isEmpty { empty } else { TableContent(columns: columns, rows: rows) }
            case .fields(let fields): fieldsContent(fields)
            case .document(let markdown): document(markdown)
            case .events(let events): agenda(events)
            case .thread(let rows): if rows.isEmpty { empty } else { thread(rows) }
            case .media(let items): if items.isEmpty { empty } else { MediaContent(items: items, onOpen: open) }
            case .app: app
            }
        }
    }

    // MARK: Lists

    @ViewBuilder
    private func list(_ rows: [WidgetModel.Row]) -> some View {
        let id = widget.serviceID
        if rows.allSatisfy({ $0.issue != nil }) {
            IssueList(rows: rows, serviceID: id, onOpen: open)
        } else if rows.allSatisfy({ $0.mail != nil }) {
            MailList(rows: rows, onOpen: open)
        } else {
            let format = format
            let timeWidth = rows.allSatisfy { $0.meeting != nil } ? MeetingRow.timeWidth(rows, format) : nil
            GrowingList(rows) { row, _, isFollowed in
                if let meeting = row.meeting {
                    LinkRow(url: row.url, label: MeetingRow.spoken(row, meeting, format), showsDivider: isFollowed, onOpen: open) {
                        MeetingRow(row: row, meeting: meeting, format: format, timeWidth: timeWidth)
                    }
                } else if let page = row.page {
                    ActionRow(row: row, label: PageRow.spoken(row, page, format), onOpen: open) {
                        PageRow(row: row, page: page, serviceID: id, format: format)
                    }
                } else {
                    LinkRow(url: row.url, label: ListItemRow.spoken(row, format), onOpen: open) { ListItemRow(row: row, format: format) }
                }
            }
        }
    }

    @ViewBuilder
    private func thread(_ rows: [WidgetModel.Row]) -> some View {
        if rows.allSatisfy({ $0.mail != nil }) {
            MailPage(subject: widget.about?.title ?? widget.title, rows: rows, about: widget.about, onOpen: open)
        } else {
            MessageList(rows: rows, serviceID: widget.serviceID, onOpen: open)
            if let about = widget.about { ActionPanel(row: about, onOpen: open) }
        }
    }

    @ViewBuilder
    private func agenda(_ events: [CalendarEvent]) -> some View {
        let all = all(events)
        let days = days(of: all)
        if all.isEmpty { empty } else if days.count == 1 {
            NEventLine(all, day: days[0].date, onOpen: open)
        } else {
            NDayLines(all, onOpen: open)
        }
        InvitationList(events: events, onOpen: open)
    }

    // MARK: One thing

    @ViewBuilder
    private func document(_ markdown: String) -> some View {
        if let about = widget.about {
            switch about.detail {
            case .issue(let issue): IssuePage(row: about, issue: issue, serviceID: widget.serviceID, markdown: markdown, onOpen: open)
            case .meeting(let meeting): MeetingPage(row: about, meeting: meeting, markdown: markdown, onOpen: open)
            case .mail(var mail):
                MailPage(subject: about.title, rows: [Self.row(about, saying: markdown, in: &mail)], about: about, onOpen: open)
            case .page, .message, nil:
                PageReader(
                    row: about, support: support(of: about), serviceID: widget.serviceID, markdown: markdown, onOpen: open
                )
            }
        } else if markdown.allSatisfy(\.isWhitespace) {
            empty
        } else {
            Collapsible(limit: 220) { MarkdownView(markdown, onOpen: open) }
        }
    }

    /// The text of a single message is the document itself.
    private static func row(_ row: WidgetModel.Row, saying text: String, in mail: inout WidgetModel.Mail) -> WidgetModel.Row {
        var row = row
        if !text.allSatisfy(\.isWhitespace) { mail.text = text }
        row.detail = .mail(mail)
        return row
    }

    private func support(of row: WidgetModel.Row) -> String {
        [row.page?.place ?? row.subtitle, row.date.map(format.ago) ?? row.trailing].compactMap(\.self).joined(separator: " · ")
    }

    @ViewBuilder
    private func fieldsContent(_ fields: [WidgetModel.Field]) -> some View {
        if fields.isEmpty, widget.about == nil { empty } else {
            VStack(alignment: .leading, spacing: NTheme.Space.s) {
                if let about = widget.about {
                    Text(about.title).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ActionPanel(row: about, onOpen: open)
                }
                FieldsContent(fields: fields)
            }
        }
    }

    // MARK: The rest

    @ViewBuilder private var app: some View {
        if let appView {
            appView(widget)
        } else {
            Text(L("Só dá para ver no \(widget.serviceName).", "It can only be seen in \(widget.serviceName)."))
                .nText(.body, NTheme.textSecondary)
        }
    }

    private var empty: some View { Text(L("Nada por aqui.", "Nothing here.")).nText(.body, NTheme.textTertiary) }

    /// Addresses come from the service, so anything that is not web or mail is ignored.
    private func open(_ url: URL) {
        if LinkPolicy.allows(url) { onOpen(url) }
    }
}

private nonisolated struct WidgetAppViewKey: EnvironmentKey {
    static let defaultValue: (@MainActor (WidgetModel) -> AnyView)? = nil
}

extension EnvironmentValues {
    /// Draws `.app` widgets, which need a web view. The app sets it once for every screen.
    public nonisolated var widgetAppView: (@MainActor (WidgetModel) -> AnyView)? {
        get { self[WidgetAppViewKey.self] }
        set { self[WidgetAppViewKey.self] = newValue }
    }
}

private nonisolated struct WidgetProjectKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
    /// The project of the conversation a widget is in. What an app asks the assistant from there stays in it.
    public nonisolated var widgetProject: UUID? {
        get { self[WidgetProjectKey.self] }
        set { self[WidgetProjectKey.self] = newValue }
    }
}

private nonisolated struct FixedNowKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

nonisolated extension EnvironmentValues {
    /// A pretend current time, so snapshots do not change from day to day.
    var nFixedNow: Date? {
        get { self[FixedNowKey.self] }
        set { self[FixedNowKey.self] = newValue }
    }
}
