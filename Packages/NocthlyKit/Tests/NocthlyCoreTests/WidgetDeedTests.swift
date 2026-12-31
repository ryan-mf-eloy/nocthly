import Foundation
import Testing
@testable import NocthlyCore

struct WidgetDeedTests {
    private let connection = UUID()

    private func action(_ kind: WidgetAction.Kind, on thing: String = "acme/app#42", connection: UUID? = nil) -> WidgetAction {
        WidgetAction(kind: kind, connectionID: connection ?? self.connection, tool: "x", arguments: [:], thing: thing)
    }

    private func deed(_ kind: WidgetAction.Kind, on thing: String = "acme/app#42", said: String? = nil, row: WidgetModel.Row? = nil, connection: UUID? = nil) -> WidgetDeed {
        WidgetDeed(date: .distantPast, action: action(kind, on: thing, connection: connection), said: said, service: "GitHub", row: row)
    }

    private func widget(_ issue: WidgetModel.Issue) -> WidgetModel {
        let all = WidgetAction.Kind.allCases.map { action($0) }
        return WidgetModel(title: "", serviceName: "GitHub", connectionID: connection, content: .list([
            .init(id: "1", title: "Agenda", detail: .issue(issue), thing: "acme/app#42", actions: all), .init(id: "2", title: "Outro", detail: .issue(issue), thing: "acme/app#7"),
        ]))
    }

    private func issue(_ widget: WidgetModel, of thing: String = "acme/app#42") -> WidgetModel.Issue? {
        if case .issue(let issue)? = widget.row(of: thing)?.detail { issue } else { nil }
    }

    private let open = WidgetModel.Issue(key: "#42", state: .open, isPullRequest: true, checks: .failed)

    @Test func whatWasDoneShowsOnItsThingOnly() {
        let after = widget(open).after([deed(.approve), deed(.rerun), deed(.merge)])
        #expect(issue(after)?.state == .merged && issue(after)?.review == .approved && issue(after)?.checks == .running)
        #expect(issue(after, of: "acme/app#7") == open)
        // The same name at another connection is another thing.
        #expect(widget(open).after([deed(.merge, connection: UUID())]) == widget(open))
        #expect(issue(widget(open).after([deed(.close), deed(.reopen)]))?.state == .open)
        #expect(issue(widget(open).after([deed(.close)]))?.state == .cancelled)
    }

    /// The card of a later answer shows how things are, and what was done before is in it already.
    @Test func whatWasDoneBeforeTheAnswerIsNotDoneAgain() {
        let answer = Date(timeIntervalSince1970: 1000)
        func merge(at seconds: Double) -> WidgetDeed { WidgetDeed(date: Date(timeIntervalSince1970: seconds), action: action(.merge), service: "GitHub") }
        #expect(widget(open).after([merge(at: 999)], since: answer) == widget(open))
        #expect(issue(widget(open).after([merge(at: 1001)], since: answer))?.state == .merged)
    }

    /// Or the button would be there again.
    @Test func whatTheAnswerDoesNotTellIsRememberedFromBefore() {
        let answer = Date.distantFuture
        #expect(issue(widget(open).after([deed(.approve)], since: answer))?.review == .approved)
        #expect(issue(widget(open).after([deed(.approve), deed(.requestChanges)], since: answer))?.review == .changesRequested)
        var told = open
        told.review = .changesRequested
        #expect(issue(widget(told).after([deed(.approve)], since: answer))?.review == .changesRequested)
        let row = WidgetModel.Row(id: "1", title: "Contrato", detail: .mail(.init(sender: "Ana")), thing: "t1", actions: [action(.reply, on: "t1"), action(.archive, on: "t1")])
        let mail = WidgetModel(title: "", serviceName: "Gmail", connectionID: connection, content: .list([row]))
        #expect(mail.after([deed(.archive, on: "t1")], since: answer).row(of: "t1")?.openActions.map(\.kind) == [.reply])
    }

    @Test func whatTheServiceShowedCountsMoreThanTheWords() {
        let task = WidgetModel.Issue(key: "NOC-1", state: .todo, assignees: ["Theo"])
        let named = issue(widget(task).after([deed(.setStatus, said: "In Review"), deed(.assignToMe)]))
        #expect(named?.stateName == "In Review" && named?.state == .review && named?.assignees.count == 2)
        let told = WidgetModel.Row(id: "x", title: "", detail: .issue(.init(key: "NOC-1", state: .done, stateName: "Pronto", assignees: ["Ana"])))
        let shown = issue(widget(task).after([deed(.setStatus, said: "In Review", row: told)]))
        #expect(shown?.state == .done && shown?.stateName == "Pronto" && shown?.assignees == ["Ana"])
    }

    @Test func theStateDecidesWhatIsLeftToDo() {
        func kinds(_ issue: WidgetModel.Issue) -> Set<WidgetAction.Kind> { Set(widget(issue).row(of: "acme/app#42")?.openActions.map(\.kind) ?? []) }
        #expect(kinds(open).isSuperset(of: [.approve, .requestChanges, .merge, .close, .rerun]) && !kinds(open).contains(.reopen))
        var merged = open
        merged.state = .merged
        #expect(kinds(merged).isDisjoint(with: [.approve, .requestChanges, .merge, .close, .rerun, .reopen]))
        var closed = open
        closed.state = .cancelled
        #expect(kinds(closed).contains(.reopen) && !kinds(closed).contains(.close))
        var draft = open
        draft.state = .draft
        #expect(!kinds(draft).contains(.merge))
        var approved = open
        (approved.review, approved.checks) = (.approved, .passed)
        #expect(!kinds(approved).contains(.approve) && !kinds(approved).contains(.rerun))
        #expect(widget(open).row(of: "acme/app#42")?.openActions.first?.kind == .rerun, "what failed comes first")
        // Nobody said how they went.
        var unknown = open
        unknown.checks = nil
        #expect(widget(unknown).row(of: "acme/app#42")?.openActions.last?.kind == .rerun)
    }

    @Test func aMailThatLeftCannotLeaveAgain() {
        let row = WidgetModel.Row(
            id: "1", title: "Contrato", detail: .mail(.init(sender: "Ana")), thing: "t1", actions: [WidgetAction.Kind.reply, .archive, .trash].map { action($0, on: "t1") }
        )
        let widget = WidgetModel(title: "", serviceName: "Gmail", connectionID: connection, content: .list([row]))
        #expect(widget.after([deed(.archive, on: "t1")]).row(of: "t1")?.openActions.map(\.kind) == [.reply, .trash])
        #expect(widget.after([deed(.trash, on: "t1")]).row(of: "t1")?.openActions.map(\.kind) == [.reply])
    }

    @Test func anAnswerToAnInvitationCanChange() {
        var event = CalendarEvent(id: "e", title: "Café", start: .distantPast, end: .distantPast, reply: .pending)
        event.actions = [WidgetAction.Kind.accept, .maybe, .decline].map { action($0, on: "e") }
        let widget = WidgetModel(title: "", serviceName: "Google Calendar", connectionID: connection, content: .events([event]))
        let after = widget.after([deed(.accept, on: "e")]).event(of: "e")
        #expect(after?.reply == .accepted && after?.openActions.map(\.kind) == [.maybe, .decline])
        #expect(widget.after([deed(.accept, on: "e"), deed(.decline, on: "e")]).event(of: "e")?.reply == .declined)
    }

    @Test func aPathReachesInsideTheArguments() {
        let filled = JSONValue.object([:]).setting("oi", at: "comments.0.content").setting("9", at: "comments.0.taskId").setting(true, at: "done")
        #expect(filled == ["comments": [["content": "oi", "taskId": "9"]], "done": true])
        #expect(filled.value(at: "comments.0.taskId") == "9" && filled.value(at: "comments.1.taskId") == nil)
        #expect(filled.setting("x", at: "comments.3") == filled, "a list has no holes")
    }
}
