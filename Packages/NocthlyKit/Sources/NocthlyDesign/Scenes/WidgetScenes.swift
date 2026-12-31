import NocthlyCore
import SwiftUI

/// What the services answer, as it sits in a conversation, and what is about to be sent to them.
enum WidgetScenes {
    static func all() -> [SnapshotScene] { agenda + work + actions + talk + pages + pictures + numbers + data + previews }

    // MARK: - Agenda

    private static var agenda: [SnapshotScene] {
        let today = WidgetSamples.today
        let head = NServiceHead(id: "google-calendar", name: "Google Calendar", place: L("sexta, 15", "Friday, 15"))
        return [
            widget("agenda", WidgetSamples.agenda(today), 230),
            // Moments of the way in: the line on its way, the first notches out, the last one still coming.
            widget("agenda-entrance-1", WidgetSamples.agenda(today), 230, entrance: 0.2),
            widget("agenda-entrance-2", WidgetSamples.agenda(today), 230, entrance: 0.45),
            widget("agenda-entrance-3", WidgetSamples.agenda(today), 230, entrance: 0.8),
            scene("agenda-open", 230) {
                head
                NEventLine(today.map(NEvent.init), chosen: 3) { _ in }
            },
            widget("agenda-overlap", WidgetSamples.agenda(WidgetSamples.overlapping), 230),
            widget("agenda-past", WidgetSamples.agenda(Array(today.prefix(2))), 190, now: WidgetSamples.at(18, 20)),
            widget("agenda-full", WidgetSamples.agenda(WidgetSamples.full), 250),
            widget("agenda-one", WidgetSamples.agenda([today[2]]), 230),
            widget("agenda-free", WidgetSamples.free, 190),
            widget("agenda-week", WidgetSamples.agenda(WidgetSamples.week), 290),
            scene("agenda-reply", 170) { ReplyStates() },
            scene("agenda-week-open", 440) {
                NServiceHead(id: "google-calendar", name: "Google Calendar", place: L("próximos dias", "coming days"))
                NDayLines(WidgetSamples.week.map(NEvent.init), openDay: WidgetSamples.at(0, 0)) { _ in }
            },
        ]
    }

    // MARK: - Issues

    private static var work: [SnapshotScene] {
        [
            widget("issues", WidgetSamples.issues, 280),
            widget("pull-requests", WidgetSamples.pullRequests, 210),
            widget("issue", WidgetSamples.issue, 260),
        ]
    }

    // MARK: - What can be done

    private static var actions: [SnapshotScene] {
        let pull = ActionSamples.pullRequest, all = ActionSamples.pullActions()
        let subject = L("Contrato da Atlas, versão final", "Atlas contract, final version")
        return [
            action("pull-request", pull, 236),
            action("pull-request-approve", pull, 310, ActionSamples.desk(.approve, of: all)),
            action("pull-request-changes", pull, 330, ActionSamples.desk(.requestChanges, of: all, text: L(
                "O rosto cobre a hora quando a reunião começa agora. Dá para deslocar o texto?", "The face covers the time when a meeting starts now. Can the text move aside?"
            ))),
            action("pull-request-merge", pull, 300, ActionSamples.desk(.merge, of: all)),
            action("pull-request-merging", pull, 300, ActionSamples.desk(.merge, of: all, .working)),
            action("pull-request-refused", pull, 330, ActionSamples.desk(.merge, of: all, .failed(
                "Head branch was modified. Review and try the merge again.", canRetry: true
            ))),
            action("pull-request-merged", pull, 236, ActionSamples.desk(after: [ActionSamples.deed(.approve), ActionSamples.deed(.merge)])),
            action("merge-request", ActionSamples.mergeRequest, 236),
            action("pull-requests-open", ActionSamples.pullRequests, 260, ActionSamples.desk(after: [ActionSamples.deed(.approve, on: "nocthly/app#212")])),
            action("issues-status", ActionSamples.issues, 420, ActionSamples.desk(.setStatus, of: ActionSamples.taskActions, serviceID: "linear", choice: "4")),
            action("mail-answer", ActionSamples.conversation, 440, ActionSamples.desk(.reply, of: ActionSamples.mailActions, title: subject, serviceID: "gmail", text: L(
                "Oi, Carla. Está tudo certo, assino hoje.", "Hi Carla, all good, I am signing it today."
            ))),
            action("mail-archived", ActionSamples.conversation, 330, ActionSamples.desk(after: [ActionSamples.deed(.archive, on: ActionSamples.mail)])),
            action("agenda-invitation", ActionSamples.agenda, 290),
            action("agenda-answering", ActionSamples.agenda, 330, ActionSamples.desk(
                .accept, of: ActionSamples.eventActions, title: L("Revisão do lançamento", "Launch review"), serviceID: "google-calendar"
            )),
            action("agenda-answered", ActionSamples.agenda, 290, ActionSamples.desk(after: [ActionSamples.deed(.accept, on: ActionSamples.event)])),
            action("messages-reply", ActionSamples.messages, 460, ActionSamples.desk(
                .reply, of: [ActionSamples.messages.about?.actions?.first].compactMap(\.self), serviceID: "slack", text: L("Aprovado, pode subir.", "Approved, go ahead.")
            )),
        ]
    }

    // MARK: - Messages and mail

    private static var talk: [SnapshotScene] {
        [
            widget("messages", WidgetSamples.messages, 300),
            widget("mail", WidgetSamples.mail, 290),
            widget("mail-account", mailOfOneAccount, 290),
            widget("mail-open", WidgetSamples.conversation, 414),
        ]
    }

    // MARK: - Documents and meetings

    private static var pages: [SnapshotScene] {
        [
            widget("pages", WidgetSamples.pages, 250),
            widget("page", WidgetSamples.page, 352),
            widget("files", WidgetSamples.files, 250),
            widget("meetings", WidgetSamples.meetings, 210),
            widget("meeting", WidgetSamples.meeting, 320),
        ]
    }

    // MARK: - Media

    private static var pictures: [SnapshotScene] {
        [
            widget("media", WidgetSamples.media, 290),
            widget("media-making", WidgetSamples.making, 290),
            widget("media-sound", WidgetSamples.sounds, 180),
        ]
    }

    // MARK: - Numbers

    private static var numbers: [SnapshotScene] {
        [
            widget("number", WidgetSamples.number, 150),
            widget("line-posthog", WidgetSamples.users, 250),
            widget("line", WidgetSamples.line, 240),
            widget("line-entrance", WidgetSamples.line, 240, entrance: 0.5),
            widget("bars", WidgetSamples.bars, 240),
        ]
    }

    // MARK: - Everything else

    private static var data: [SnapshotScene] {
        [
            widget("table", WidgetSamples.table, 250),
            widget("fields", WidgetSamples.fields, 230),
            widget("list", WidgetSamples.list, 290),
            widget("empty", WidgetModel(title: L("Busca: túnel", "Search: tunnel"), serviceName: "GitHub", serviceID: "github", content: .list([])), 110),
        ]
    }

    // MARK: - What is about to be sent

    private static var previews: [SnapshotScene] {
        [
            preview("message", "slack", "Slack", "slack_send_message", WidgetSamples.sentMessage, 140),
            preview("mail", "gmail", "Gmail", "create_draft", WidgetSamples.sentMail, 300),
            preview("mail-account", "gmail", "Gmail", "create_draft", WidgetSamples.sentMail, 300, account: "ana@acme.exemplo"),
            preview("event", "google-calendar", "Google Calendar", "create_event", WidgetSamples.sentEvent, 254),
            preview("issue", "linear", "Linear", "save_issue", WidgetSamples.sentIssue, 166),
            preview("page", "notion", "Notion", "notion-create-pages", WidgetSamples.sentPage, 252),
            preview("reminder", "apple", L("Lembretes", "Reminders"), "reminder_create", WidgetSamples.sentReminder, 150),
        ]
    }

    // MARK: - Pieces

    private static func widget(
        _ name: String, _ model: WidgetModel, _ height: CGFloat, now: Date = WidgetSamples.now, entrance: Double? = nil
    ) -> SnapshotScene {
        scene(name, height, now: now, entrance: entrance) { WidgetView(widget: model) { _ in } }
    }

    private static func action(_ name: String, _ model: WidgetModel, _ height: CGFloat, _ desk: WidgetDesk = ActionSamples.desk()) -> SnapshotScene {
        scene("action-\(name)", height) { WidgetView(widget: model) { _ in }.environment(\.widgetDesk, desk) }
    }

    private static func preview(
        _ name: String, _ id: String, _ service: String, _ tool: String, _ arguments: JSONValue, _ height: CGFloat, account: String? = nil
    ) -> SnapshotScene {
        scene("preview-\(name)", height) {
            ActionPreview(serviceID: id, serviceName: service, account: account, toolName: tool, arguments: arguments)
        }
    }

    /// With more than one at the service, the head says whose it is.
    private static var mailOfOneAccount: WidgetModel {
        var mail = WidgetSamples.mail
        mail.account = "ana@acme.exemplo"
        return mail
    }

    /// As wide as an answer in the panel.
    private static func scene(
        _ name: String, _ height: CGFloat, now: Date = WidgetSamples.now, entrance: Double? = nil, @ViewBuilder content: () -> some View
    ) -> SnapshotScene {
        let view = VStack(alignment: .leading, spacing: NTheme.Space.m) { content() }
            .padding(NTheme.Space.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.nFixedNow, now)
            .environment(\.nEntrance, entrance)
            .nocthlyEnvironment()
        return SnapshotScene("widget-\(name)", size: CGSize(width: NotchLayout.panelWidth, height: height)) { view }
    }
}

/// Before and after an answer, with the others in sight again, on its way, and what an account shows.
private struct ReplyStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.xl) {
            HStack(spacing: NTheme.Space.xl) {
                ForEach([EventReply.pending, .accepted, .tentative, .declined], id: \.self) { reply($0) }
            }
            HStack(spacing: NTheme.Space.xl) {
                ForEach([EventReply.accepted, .tentative, .declined], id: \.self) { reply($0, isOpen: true) }
                reply(.accepted, isSending: true)
            }
            NCalendarPicker([
                .init(id: "1", name: L("Trabalho", "Work"), colorHex: "#7C7CFF"),
                .init(id: "2", name: L("Time de produto", "Product team"), colorHex: "#33B679"),
                .init(id: "3", name: L("Feriados no Brasil", "Holidays in Brazil"), colorHex: "#F6BF26"),
                .init(id: "4", name: L("Pessoal", "Personal"), colorHex: "#E67C73"),
            ], hidden: ["3"]) { _ in }
        }
    }

    private func reply(_ reply: EventReply, isSending: Bool = false, isOpen: Bool = false) -> some View {
        ReplyNotches(reply: reply, paint: EventPaint(hex: "#34D399"), isSending: isSending, isOpen: isOpen) { _ in }
    }
}
