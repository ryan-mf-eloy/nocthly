import Foundation
import NocthlyCore

/// The widgets of the samples with what can be done to them, and one that was opened.
enum ActionSamples {
    private static let connection = UUID()

    private static func action(
        _ kind: WidgetAction.Kind, on thing: String, _ tool: String, _ arguments: JSONValue = [:], input: WidgetAction.Input? = nil, name: String? = nil
    ) -> WidgetAction {
        WidgetAction(kind: kind, connectionID: connection, tool: tool, arguments: arguments, input: input, thing: thing, name: name)
    }

    private static func text(isRequired: Bool = true) -> WidgetAction.Input { .text(argument: "body", isRequired: isRequired) }

    // MARK: - GitHub

    static let pull = "nocthly/app#214"

    static func pullActions(on thing: String = pull) -> [WidgetAction] {
        let place: JSONValue = ["owner": "nocthly", "repo": "app", "pullNumber": 214, "commitID": "4f2a91c0d7"]
        return [
            action(.rerun, on: thing, "actions_run_trigger", ["run_id": 98_712], name: thing),
            action(.approve, on: thing, "pull_request_review_write", place, input: text(isRequired: false), name: thing),
            action(.merge, on: thing, "merge_pull_request", place.setting("4f2a91c0d7", at: "expectedHeadSha"), input: .choice(argument: "merge_method", options: [
                .init(id: "squash", title: "squash"), .init(id: "merge", title: "merge"), .init(id: "rebase", title: "rebase"),
            ]), name: thing),
            action(.comment, on: thing, "add_issue_comment", place, input: text(), name: thing),
            action(.requestChanges, on: thing, "pull_request_review_write", place, input: text(), name: thing),
            action(.close, on: thing, "update_pull_request", place, name: thing),
        ]
    }

    static var pullRequest: WidgetModel {
        let row = WidgetModel.Row(
            id: "214", title: L("Desenha a agenda numa linha", "Draw the calendar on a line"), url: URL(string: "https://example.com/214"),
            detail: .issue(.init(
                key: "#214", state: .open, labels: [.init("Design", colorHex: "#F472B6")], assignees: ["Marina Alves"], isPullRequest: true, checks: .passed, review: .waiting
            )), thing: pull, actions: pullActions()
        )
        return WidgetModel(
            title: "#214", serviceName: "GitHub", serviceID: "github", connectionID: connection, account: "marina-alves", content: .document(markdown: L(
                "Troca a lista de compromissos por uma linha do tempo. O próximo fica maior e abre ao passar o mouse.",
                "Replaces the list of events with a line of time. The next one is larger and opens under the pointer."
            )), openURL: row.url, place: "nocthly/app", about: row
        )
    }

    static var pullRequests: WidgetModel {
        var model = WidgetSamples.pullRequests
        model.connectionID = connection
        model.account = "marina-alves"
        guard case .list(let rows) = model.content else { return model }
        model.content = .list(rows.enumerated().map { index, row in
            var row = row
            row.thing = "nocthly/app#\([214, 212, 211, 208][index])"
            row.actions = pullActions(on: row.thing ?? "")
            return row
        })
        return model
    }

    // MARK: - GitLab

    static var mergeRequest: WidgetModel {
        let thing = "acme/app!42", place: JSONValue = ["project_id": "acme/app", "merge_request_iid": 42]
        let row = WidgetModel.Row(
            id: "42", title: L("Desenha a agenda numa linha", "Draw the calendar on a line"), url: URL(string: "https://example.com/42"),
            detail: .issue(.init(key: "#42", state: .open, assignees: ["Marina Alves"], isPullRequest: true, checks: .passed)), thing: thing, actions: [
                action(.approve, on: thing, "save_merge_request_review", place, name: thing), action(.merge, on: thing, "accept_merge_request", place, name: thing),
                action(.comment, on: thing, "save_note", place, input: text(), name: thing), action(.close, on: thing, "save_merge_request", place, name: thing),
            ]
        )
        return WidgetModel(
            title: "#42", serviceName: "GitLab", serviceID: "gitlab", connectionID: connection, content: .document(markdown: L(
                "Troca a lista de compromissos por uma linha do tempo.", "Replaces the list of events with a line of time."
            )), openURL: row.url, place: "acme/app", about: row
        )
    }

    static func deed(_ kind: WidgetAction.Kind, on thing: String = pull, said: String? = nil) -> WidgetDeed {
        WidgetDeed(date: WidgetSamples.now, action: action(kind, on: thing, ""), said: said, service: "GitHub")
    }

    // MARK: - Linear

    static let task = "NOC-148"

    static var taskActions: [WidgetAction] {
        [
            action(.setStatus, on: task, "save_issue", ["id": "NOC-148"], input: .choice(argument: "state", options: [
                .init(id: "1", title: L("A fazer", "To do")), .init(id: "2", title: L("Em andamento", "In progress")), .init(id: "3", title: L("Em revisão", "In review")),
                .init(id: "4", title: L("Concluída", "Done")),
            ]), name: task),
            action(.comment, on: task, "save_comment", ["issueId": "NOC-148"], input: text(), name: task),
            action(.assignToMe, on: task, "save_issue", ["id": "NOC-148", "assignee": "me"], name: task),
        ]
    }

    static var issues: WidgetModel {
        var model = WidgetSamples.issues
        model.connectionID = connection
        model.account = "Nocthly"
        guard case .list(var rows) = model.content else { return model }
        for index in rows.indices where rows[index].issue?.key == task {
            rows[index].thing = task
            rows[index].actions = taskActions
        }
        model.content = .list(rows)
        return model
    }

    // MARK: - Mail, calendar and chat

    static let mail = "t1"

    static var mailActions: [WidgetAction] {
        [
            action(.reply, on: mail, "create_draft", [
                "to": ["carla@example.com"], "subject": .string("Re: " + L("Contrato da Atlas, versão final", "Atlas contract, final version")), "replyToMessageId": "m2",
            ], input: text()),
            action(.archive, on: mail, "unlabel_thread", ["threadId": "t1"]),
            action(.trash, on: mail, "trash_thread", ["threadId": "t1"]),
        ]
    }

    static var conversation: WidgetModel {
        var model = WidgetSamples.conversation
        model.connectionID = connection
        model.account = "marina@example.com"
        model.about = .init(id: mail, title: model.title, url: model.openURL, thing: mail, actions: mailActions)
        if case .thread(var rows) = model.content, let last = rows.indices.last, case .mail(var message)? = rows[last].detail {
            message.text = L("Oi, Marina. Segue a versão com os prazos que combinamos ontem.", "Hi Marina, here is the version with the dates we agreed on yesterday.")
            rows[last].detail = .mail(message)
            model.content = .thread(rows)
        }
        return model
    }

    static let event = "c"

    static var eventActions: [WidgetAction] {
        [WidgetAction.Kind.accept, .maybe, .decline].map { action($0, on: event, "respond_to_event", ["eventId": "c", "responseStatus": "accepted"]) }
    }

    static var agenda: WidgetModel {
        var events = WidgetSamples.today
        for index in events.indices where events[index].id == event {
            events[index].reply = .pending
            events[index].actions = eventActions
        }
        var model = WidgetSamples.agenda(events)
        model.connectionID = connection
        model.account = "marina@example.com"
        return model
    }

    static let thread = "C1/1"

    static var messages: WidgetModel {
        var model = WidgetSamples.messages
        model.connectionID = connection
        model.account = "Nocthly"
        model.about = .init(id: thread, title: "", thing: thread, actions: [
            action(.reply, on: thread, "slack_send_message", ["channel_id": "C1", "thread_ts": "1"], input: .text(argument: "message", isRequired: true)),
        ])
        return model
    }

    // MARK: - What goes on

    /// With one action opened, at some point of its way.
    static func desk(
        _ kind: WidgetAction.Kind? = nil, of actions: [WidgetAction] = [], _ stage: WidgetActionDraft.Stage = .ready, title: String = "", serviceID: String = "github",
        text: String = "", choice: String? = nil, after deeds: [WidgetDeed] = []
    ) -> WidgetDesk {
        let desk = WidgetDesk(Nobody(), conversationID: nil)
        desk.show(deeds)
        for deed in deeds { desk.toggle(place(of: deed.action.thing)) }
        if let action = actions.first(where: { $0.kind == kind }) {
            desk.show(stage, action, at: place(of: action.thing), title: title, serviceID: serviceID, text: text, choice: choice)
        }
        return desk
    }

    private static func place(of thing: String) -> WidgetDesk.Place { .init(card: "", connectionID: connection, thing: thing) }

    private struct Nobody: WidgetActing {
        func perform(_ action: WidgetAction, input: String?, in conversationID: UUID?) async throws -> WidgetDeed { throw WidgetActionError.unavailable }
    }
}
