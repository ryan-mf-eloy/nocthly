import Foundation
import NocthlyCore
import Testing
@testable import NocthlyMCP

/// A connection and what its server says it takes. The schemas are the vendors' own, without the words.
private struct Service {
    var connection: ConnectionConfig
    var tools: [ToolDescriptor] = []

    init(_ id: String?, account: String? = nil, _ tools: [(name: String, schema: String)] = [], access: [String: ToolAccess] = [:], forms: Set<String> = []) throws {
        connection = id.map(ConnectionConfig.service) ?? .custom()
        connection.account = account
        self.tools = try tools.map { name, schema in
            ToolDescriptor(
                name: "x_\(name)", title: name, description: "", inputSchema: try JSONValue(parsing: schema), access: access[name] ?? .write,
                origin: .connection(id: connection.id, toolName: name), appResourceURI: forms.contains(name) ? "ui://x/\(name)" : nil
            )
        }
    }

    func widget(_ tool: String, _ json: String, arguments: JSONValue = [:]) -> WidgetModel? {
        let descriptor = tools.first { $0.origin == .connection(id: connection.id, toolName: tool) }
            ?? ToolDescriptor(name: "x_\(tool)", title: tool, description: "", inputSchema: [:], access: .read, origin: .connection(id: connection.id, toolName: tool))
        return WidgetMapper.widget(
            call: ToolCall(id: "1", name: descriptor.name, arguments: arguments), tool: descriptor, result: .text(json, callID: "1"), connection: connection, tools: tools
        )
    }

    func thing(_ tool: String, _ json: String, arguments: JSONValue = [:]) throws -> WidgetModel.Row {
        let made = try #require(widget(tool, json, arguments: arguments))
        return try #require(made.about ?? made.rows.first)
    }

    func thing(_ json: String) throws -> WidgetModel.Row { try thing("get", json) }

    func outcome(of action: WidgetAction, _ json: String, isError: Bool = false) throws -> WidgetModel? {
        let tool = tools.first { $0.origin == .connection(id: connection.id, toolName: action.tool) }
        return try ActionReplies.outcome(of: action, .text(json, callID: "1", isError: isError), tool: tool, connection: connection)
    }
}

extension WidgetModel {
    fileprivate var rows: [Row] {
        switch content {
        case .list(let rows), .thread(let rows): rows
        default: []
        }
    }
    fileprivate var events: [CalendarEvent] { if case .events(let events) = content { events } else { [] } }
}

extension WidgetModel.Row {
    fileprivate func action(_ kind: WidgetAction.Kind) throws -> WidgetAction { try #require(actions?.first { $0.kind == kind }) }
    fileprivate var kinds: [WidgetAction.Kind] { (actions ?? []).map(\.kind) }
}

extension WidgetAction {
    fileprivate func answered(_ json: String, isError: Bool = false, by service: String = "GitHub") throws -> WidgetAction {
        try ActionReplies.completed(self, with: .text(json, callID: "1", isError: isError), service: service)
    }
}

private let where_ = #""owner":{"type":"string"},"repo":{"type":"string"}"#

@Suite struct GitHubActionTests {
    static let tools = [
        ("pull_request_review_write", #"{"type":"object","properties":{"method":{"enum":["create","submit_pending"],"type":"string"},"event":{"enum":["APPROVE","REQUEST_CHANGES","COMMENT"],"type":"string"},"body":{"type":"string"},"commitID":{"type":"string"},\#(where_),"pullNumber":{"type":"number"}},"required":["method","owner","repo","pullNumber"]}"#),
        ("merge_pull_request", #"{"type":"object","properties":{"merge_method":{"enum":["merge","squash","rebase"],"type":"string"},"expectedHeadSha":{"type":"string"},\#(where_),"pullNumber":{"type":"number"}},"required":["owner","repo","pullNumber"]}"#),
        ("add_issue_comment", #"{"type":"object","properties":{"body":{"type":"string"},"issue_number":{"type":"number"},\#(where_)},"required":["owner","repo","issue_number"]}"#),
        ("update_pull_request", #"{"type":"object","properties":{"state":{"enum":["open","closed"],"type":"string"},\#(where_),"pullNumber":{"type":"number"}},"required":["owner","repo","pullNumber"]}"#),
        ("issue_write", #"{"type":"object","properties":{"method":{"enum":["create","update"],"type":"string"},"issue_number":{"type":"number"},"state":{"enum":["open","closed"],"type":"string"},"state_reason":{"enum":["completed","not_planned"],"type":"string"},"assignees":{"items":{"type":"string"},"type":"array"},\#(where_)},"required":["method","owner","repo"]}"#),
        ("actions_run_trigger", #"{"type":"object","properties":{"method":{"enum":["run_workflow","rerun_failed_jobs"],"type":"string"},"run_id":{"type":"number"},\#(where_)},"required":["method","owner","repo"]}"#),
        ("pull_request_read", #"{"type":"object","properties":{"method":{"enum":["get","get_check_runs"],"type":"string"},\#(where_),"pullNumber":{"type":"number"}},"required":["method","owner","repo","pullNumber"]}"#),
        ("get_me", #"{"type":"object","properties":{}}"#),
    ]
    static let access: [String: ToolAccess] = ["actions_run_trigger": .destructive, "pull_request_read": .read, "get_me": .read]
    static let place: JSONValue = ["owner": "acme", "repo": "app"]

    private func gitHub(account: String? = nil, without missing: Set<String> = [], forms: Set<String> = ["issue_write", "update_pull_request"]) throws -> Service {
        try Service("github", account: account, Self.tools.filter { !missing.contains($0.0) }, access: Self.access, forms: forms)
    }

    private let pull = #"{"number":42,"title":"Agenda on a line","state":"open","html_url":"https://github.com/acme/app/pull/42","user":{"login":"theo"},"head":{"ref":"agenda","sha":"4f2a91c"},"base":{"ref":"main","repo":{"full_name":"acme/app"}},"mergeable_state":"clean"}"#

    @Test func aPullRequestCarriesWhatItReallyIs() throws {
        let row = try gitHub().thing(pull)
        #expect(row.thing == "acme/app#42")
        #expect(row.kinds == [.approve, .merge, .comment, .requestChanges, .close, .reopen])
        #expect(row.openActions.map(\.kind) == [.approve, .merge, .comment, .requestChanges, .close])
        // GitHub's server does not say how the checks went, only that something is in the way.
        let blocked = try gitHub().thing(pull.replacingOccurrences(of: "\"clean\"", with: "\"blocked\""))
        #expect(blocked.openActions.map(\.kind) == [.approve, .merge, .comment, .requestChanges, .close, .rerun])

        let approve = try row.action(.approve)
        #expect(approve.arguments == ["method": "create", "event": "APPROVE", "owner": "acme", "repo": "app", "pullNumber": 42, "commitID": "4f2a91c"])
        #expect(approve.input == .text(argument: "body", isRequired: false) && approve.name == "acme/app#42")
        #expect(try row.action(.requestChanges).input == .text(argument: "body", isRequired: true))

        let merge = try row.action(.merge)
        #expect(merge.question == nil, "the head was in the result")
        #expect(merge.arguments(with: "squash") == ["owner": "acme", "repo": "app", "pullNumber": 42, "expectedHeadSha": "4f2a91c", "merge_method": "squash"])
        #expect(try row.action(.comment).arguments(with: "Boa!") == ["owner": "acme", "repo": "app", "issue_number": 42, "body": "Boa!"])
        // Its form is what the person confirmed here.
        #expect(try row.action(.close).arguments == ["owner": "acme", "repo": "app", "pullNumber": 42, "state": "closed", "_ui_submitted": true])
    }

    @Test func aListKnowsItsPlaceFromTheCallAndAsksForTheHead() throws {
        let service = try gitHub()
        let list = #"[{"number":42,"title":"Agenda","state":"open","pull_request":{},"html_url":"https://github.com/acme/app/pull/42","user":{"login":"theo"}},{"number":43,"title":"Other","state":"open","pull_request":{},"user":{"login":"theo"}}]"#
        let rows = try #require(service.widget("list_pull_requests", list, arguments: Self.place)).rows
        #expect(rows.map(\.thing) == ["acme/app#42", "acme/app#43"])
        let merge = try rows[0].action(.merge)
        #expect(merge.arguments["expectedHeadSha"] == nil)
        #expect(merge.question?.tool == "pull_request_read" && merge.question?.arguments == ["method": "get", "owner": "acme", "repo": "app", "pullNumber": 42])
        #expect(try merge.answered(pull).arguments["expectedHeadSha"] == "4f2a91c")
        #expect(throws: WidgetActionError.unknown) { try merge.answered("{}") }
        #expect(throws: WidgetActionError.refused("Not Found")) { try merge.answered(#"{"message":"Not Found"}"#, isError: true) }
        // Without the way to ask, it would merge something nobody saw.
        #expect(try !gitHub(without: ["pull_request_read"]).thing("list", list, arguments: Self.place).kinds.contains(.merge))
        // Nothing says where this one is.
        #expect(try service.thing("list", #"[{"number":42,"title":"Agenda","state":"open","pull_request":{}}]"#).actions == nil)
    }

    @Test func onlyWhatTheServerTakes() throws {
        #expect(try gitHub(without: ["merge_pull_request", "update_pull_request", "actions_run_trigger"]).thing(pull).kinds == [.approve, .comment, .requestChanges])
        #expect(try Service("github").thing(pull).actions == nil)
        // One of the vendor's tools under an unknown name, or another service with the same names.
        #expect(try Service(nil, Self.tools).thing(pull).actions == nil)
        // The same tool with other arguments.
        let other = try Service("github", [("merge_pull_request", #"{"type":"object","properties":{"owner":{"type":"string"},"repo":{"type":"string"},"pull":{"type":"number"}}}"#), ("add_issue_comment", #"{"type":"object","properties":{"body":{"type":"string"},"issue_number":{"type":"number"},"owner":{"type":"string"},"repo":{"type":"string"},"token":{"type":"string"}},"required":["owner","repo","issue_number","token"]}"#)])
        #expect(try other.thing(pull).actions == nil)
        // An older server wanted the number as text, and had less to say about the way.
        let old = try Service("github", [("merge_pull_request", #"{"type":"object","properties":{"merge_method":{"enum":["merge","squash"],"type":"string"},"expectedHeadSha":{"type":"string"},"owner":{"type":"string"},"repo":{"type":"string"},"pullNumber":{"type":"string"}}}"#)])
        let merge = try old.thing(pull).action(.merge)
        #expect(merge.arguments["pullNumber"] == "42")
        #expect(merge.input == .choice(argument: "merge_method", options: [.init(id: "squash", title: "squash"), .init(id: "merge", title: "merge")]))
    }

    @Test func aRepositoryMayAllowFewerWaysToMerge() throws {
        let one = pull.replacingOccurrences(of: #""full_name":"acme/app""#, with: #""full_name":"acme/app","allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false"#)
        #expect(try gitHub().thing(one).action(.merge).input == .choice(argument: "merge_method", options: [.init(id: "squash", title: "squash")]))
    }

    @Test func nobodyApprovesTheirOwn() throws {
        #expect(try gitHub(account: "Theo").thing(pull).kinds == [.merge, .comment, .close, .reopen])
        let approve = try gitHub(account: "work").thing(pull).action(.approve)
        #expect(approve.question?.tool == "get_me" && approve.question?.subject == .otherThan("theo"))
        #expect(throws: WidgetActionError.isOwn) { try approve.answered(#"{"login":"theo","id":1}"#) }
        #expect(try approve.answered(#"{"login":"marina"}"#).question == nil)
    }

    @Test(arguments: [("closed", "", [.comment, .reopen]), ("closed", #","merged_at":"2026-01-20T10:00:00Z""#, [.comment]), ("open", #","draft":true"#, [.approve, .comment, .requestChanges, .close])] as [(String, String, [WidgetAction.Kind])])
    func theStateLeavesSomeOpen(state: String, more: String, kinds: [WidgetAction.Kind]) throws {
        let json = pull.replacingOccurrences(of: #""state":"open""#, with: #""state":"\#(state)"\#(more)"#)
        #expect(try gitHub().thing(json).openActions.map(\.kind) == kinds)
    }

    @Test func whatFailedRunsAgain() throws {
        let failing = pull.replacingOccurrences(of: #""mergeable_state":"clean""#, with: #""statusCheckRollup":{"state":"FAILURE"}"#)
        let rerun = try #require(try gitHub().thing(failing).openActions.first)
        #expect(rerun.kind == .rerun && rerun.question?.arguments["method"] == "get_check_runs")
        let ready = try rerun.answered(#"{"total_count":2,"check_runs":[{"name":"lint","conclusion":"success","details_url":"https://github.com/acme/app/actions/runs/1/job/2"},{"name":"test","conclusion":"failure","details_url":"https://github.com/acme/app/actions/runs/987/job/3"}]}"#)
        #expect(ready.arguments == ["method": "rerun_failed_jobs", "owner": "acme", "repo": "app", "run_id": 987])
        #expect(throws: WidgetActionError.unknown) { try rerun.answered(#"{"check_runs":[{"conclusion":"failure","details_url":"https://ci.example.com/7"}]}"#) }
        #expect(throws: WidgetActionError.nothingFailed) { try rerun.answered(#"{"check_runs":[{"conclusion":"success"}]}"#) }
    }

    @Test func anIssueKeepsWhoeverWasThere() throws {
        let service = try gitHub()
        let row = try service.thing("issue_read", #"{"number":12,"title":"Crash","state":"open","assignees":[{"login":"theo"}]}"#, arguments: ["owner": "acme", "repo": "app", "issue_number": 12])
        #expect(row.openActions.map(\.kind) == [.comment, .close, .assignToMe])
        let assign = try row.action(.assignToMe).answered(#"{"login":"ana"}"#)
        #expect(assign.arguments["assignees"] == ["theo", "ana"] && assign.arguments["_ui_submitted"] == true)
        #expect(try row.action(.assignToMe).answered(#"{"login":"theo"}"#).arguments["assignees"] == ["theo"])
        // Asked for without this field: nobody knows who would lose it.
        let short = try service.thing("issue_read", #"{"number":12,"title":"Crash","state":"open"}"#, arguments: ["owner": "acme", "repo": "app", "issue_number": 12])
        #expect(!short.kinds.contains(.assignToMe) && short.kinds.contains(.comment))
        // A search says it by leaving it out.
        let found = #"{"items":[{"number":12,"title":"Crash","state":"open"}]}"#
        let free = try service.thing("search_issues", found, arguments: Self.place)
        #expect(try free.action(.assignToMe).answered(#"{"login":"ana"}"#).arguments["assignees"] == ["ana"])
        #expect(try !service.thing("search_issues", found, arguments: ["owner": "acme", "repo": "app", "fields": ["number", "title"]]).kinds.contains(.assignToMe))
        #expect(try gitHub(forms: []).thing("issue_read", #"{"number":12,"title":"Crash","state":"open"}"#, arguments: Self.place).action(.close).arguments["_ui_submitted"] == nil)
    }

    @Test func readsWhatCameOfIt() throws {
        let service = try gitHub()
        let merge = try service.thing(pull).action(.merge), close = try service.thing(pull).action(.close)
        #expect(try service.outcome(of: merge, #"{"sha":"abc","merged":true,"message":"Pull Request successfully merged"}"#) == nil)
        #expect(throws: WidgetActionError.refused("Head branch was modified")) { try service.outcome(of: merge, #"{"merged":false,"message":"Head branch was modified"}"#) }
        #expect(throws: WidgetActionError.refused("failed to merge pull request: 405 Merge conflict")) {
            try service.outcome(of: merge, "failed to merge pull request:\n405 Merge conflict", isError: true)
        }
        #expect(throws: WidgetActionError.needsBrowser) { try service.outcome(of: close, #"{"status":"awaiting_user_submission","message":"An interactive form is being shown"}"#) }
        let after = try service.outcome(of: close, pull.replacingOccurrences(of: #""state":"open""#, with: #""state":"closed""#))
        #expect(after?.row(of: "acme/app#42") != nil)
        // The answer is about something else.
        #expect(try service.outcome(of: close, pull.replacingOccurrences(of: "42", with: "7")) == nil)
    }
}

@Suite struct OtherActionTests {
    @Test func linear() throws {
        let service = try Service("linear", [
            ("save_issue", #"{"type":"object","properties":{"id":{"type":"string"},"state":{"type":"string"},"assignee":{"type":["string","null"]}}}"#),
            ("save_comment", #"{"type":"object","properties":{"issueId":{"type":"string"},"body":{"type":"string"}},"required":["body"]}"#),
            ("list_issue_statuses", #"{"type":"object","properties":{"team":{"type":"string"}},"required":["team"]}"#),
        ], access: ["list_issue_statuses": .read])
        let row = try service.thing(#"{"id":"NOC-142","title":"Fix the clock","status":"Todo","statusType":"unstarted","team":"Nocthly","teamId":"t1"}"#)
        #expect(row.kinds == [.setStatus, .comment, .assignToMe])
        let status = try row.action(.setStatus)
        #expect(status.question?.arguments == ["team": "t1"])
        let ready = try status.answered(#"[{"id":"s1","type":"started","name":"In Progress"},{"id":"s2","type":"completed","name":"Done"}]"#)
        #expect(ready.input == .choice(argument: "state", options: [.init(id: "s1", title: "In Progress"), .init(id: "s2", title: "Done")]))
        #expect(ready.arguments(with: "s2") == ["id": "NOC-142", "state": "s2"])
        #expect(try row.action(.assignToMe).arguments == ["id": "NOC-142", "assignee": "me"])
        #expect(throws: WidgetActionError.unknown) { try status.answered("[]") }
        // Without the team nobody can say what the choices are.
        #expect(try service.thing(#"{"id":"NOC-142","title":"Fix the clock","status":"Todo"}"#).kinds == [.comment, .assignToMe])
        let after = try service.outcome(of: ready, #"{"id":"NOC-142","title":"Fix the clock","status":"Done","statusType":"completed"}"#)
        #expect(after?.row(of: "NOC-142") != nil)
    }

    @Test func jira() throws {
        let service = try Service("atlassian", [
            ("transitionJiraIssue", #"{"type":"object","properties":{"cloudId":{"type":"string"},"issueIdOrKey":{"type":"string"},"transition":{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}},"required":["cloudId","issueIdOrKey","transition"]}"#),
            ("getTransitionsForJiraIssue", #"{"type":"object","properties":{"cloudId":{"type":"string"},"issueIdOrKey":{"type":"string"}},"required":["cloudId","issueIdOrKey"]}"#),
            ("addCommentToJiraIssue", #"{"type":"object","properties":{"cloudId":{"type":"string"},"issueIdOrKey":{"type":"string"},"commentBody":{"type":"string"},"contentFormat":{"enum":["markdown","adf"],"type":"string"}},"required":["cloudId","issueIdOrKey","commentBody"]}"#),
            ("editJiraIssue", #"{"type":"object","properties":{"cloudId":{"type":"string"},"issueIdOrKey":{"type":"string"},"fields":{"type":"object"}},"required":["cloudId","issueIdOrKey","fields"]}"#),
            ("atlassianUserInfo", #"{"type":"object","properties":{}}"#),
        ], access: ["getTransitionsForJiraIssue": .read, "atlassianUserInfo": .read])
        let json = #"{"key":"APP-7","fields":{"summary":"Slow list","status":{"name":"To Do","statusCategory":{"key":"new"}}}}"#
        let row = try service.thing("getJiraIssue", json, arguments: ["cloudId": "site-1", "issueIdOrKey": "APP-7"])
        #expect(row.thing == "site-1/APP-7" && row.kinds == [.setStatus, .comment, .assignToMe])
        let ready = try row.action(.setStatus).answered(#"{"transitions":[{"id":"11","name":"Start work","to":{"name":"In Progress"}},{"id":"31","name":"Close","isAvailable":false,"to":{"name":"Done"}}]}"#)
        #expect(ready.input == .choice(argument: "transition.id", options: [.init(id: "11", title: "In Progress")]))
        #expect(ready.arguments(with: "11") == ["cloudId": "site-1", "issueIdOrKey": "APP-7", "transition": ["id": "11"]])
        #expect(try row.action(.comment).arguments(with: "oi") == ["cloudId": "site-1", "issueIdOrKey": "APP-7", "contentFormat": "markdown", "commentBody": "oi"])
        #expect(try row.action(.assignToMe).answered(#"{"account_id":"5b1","email":"ana@example.com"}"#).arguments["fields"] == ["assignee": ["id": "5b1"]])
        #expect(try service.thing(json).actions == nil, "nothing says on which site")
    }

    @Test func todoistAndClickUp() throws {
        let todoist = try Service("todoist", [
            ("complete-tasks", #"{"type":"object","properties":{"ids":{"type":"array","items":{"type":"string"}}},"required":["ids"]}"#),
            ("uncomplete-tasks", #"{"type":"object","properties":{"ids":{"type":"array","items":{"type":"string"}}},"required":["ids"]}"#),
            ("add-comments", #"{"type":"object","properties":{"comments":{"type":"array","items":{"type":"object","properties":{"taskId":{"type":"string"},"content":{"type":"string"}},"required":["content"]}}},"required":["comments"]}"#),
        ])
        let task = try todoist.thing("find-tasks", #"{"tasks":[{"id":"t9","content":"Buy paper","projectId":"p","priority":"p4"},{"id":"t8","content":"Print","projectId":"p","priority":"p1"}]}"#)
        #expect(task.openActions.map(\.kind) == [.close, .comment])
        #expect(try task.action(.close).arguments == ["ids": ["t9"]])
        #expect(try task.action(.comment).arguments(with: "ok") == ["comments": [["taskId": "t9", "content": "ok"]]])
        #expect(throws: WidgetActionError.refused("Task not found")) {
            try todoist.outcome(of: task.action(.close), #"{"completed":[],"failures":[{"item":"t9","error":"Task not found"}]}"#)
        }

        let clickUp = try Service("clickup", [
            ("clickup_update_task", #"{"type":"object","properties":{"task_id":{"type":"string"},"status":{"type":"string"},"assignees":{"type":"array","items":{"type":"string"}}},"required":["task_id"]}"#),
            ("clickup_get_task", #"{"type":"object","properties":{"task_id":{"type":"string"},"expand_statuses":{"type":"boolean"}},"required":["task_id"]}"#),
            ("clickup_create_comment", #"{"type":"object","properties":{"entity_type":{"enum":["task","list"],"type":"string"},"entity_id":{"type":"string"},"comment_text":{"type":"string"}},"required":["entity_id","comment_text"]}"#),
        ], access: ["clickup_get_task": .read])
        let row = try clickUp.thing(#"{"id":"86a","name":"Fix the door","status":{"status":"to do","type":"open"},"assignees":[{"id":7,"username":"Theo"}],"url":"https://app.clickup.com/t/86a"}"#)
        #expect(row.kinds == [.setStatus, .comment, .assignToMe])
        let ready = try row.action(.setStatus).answered(#"{"id":"86a","available_statuses":[{"id":"x","status":"to do"},{"id":"y","status":"complete"}]}"#)
        #expect(ready.arguments(with: "complete") == ["task_id": "86a", "status": "complete"])
        #expect(try row.action(.assignToMe).arguments == ["task_id": "86a", "assignees": ["7", "me"]])
        #expect(try row.action(.comment).arguments(with: "ok") == ["entity_type": "task", "entity_id": "86a", "comment_text": "ok"])
    }

    @Test func aMailIsAnsweredWithADraft() throws {
        let service = try Service("gmail", [
            ("create_draft", #"{"type":"object","properties":{"to":{"type":"array","items":{"type":"string"}},"subject":{"type":"string"},"body":{"type":"string"},"replyToMessageId":{"type":"string"}}}"#),
            ("get_thread", #"{"type":"object","properties":{"threadId":{"type":"string"},"messageFormat":{"type":"string","enum":["MINIMAL","FULL_CONTENT"]}},"required":["threadId"]}"#),
            ("unlabel_thread", #"{"type":"object","properties":{"threadId":{"type":"string"},"labelIds":{"type":"array","items":{"type":"string"}}},"required":["threadId","labelIds"]}"#),
            ("trash_thread", #"{"type":"object","properties":{"threadId":{"type":"string"}},"required":["threadId"]}"#),
        ], access: ["get_thread": .read, "unlabel_thread": .destructive, "trash_thread": .destructive])
        let thread = try service.thing("get_thread", try fixture("gmail-thread.json"), arguments: ["threadId": "t1"])
        #expect(thread.thing == "t1" && thread.kinds == [.reply, .archive, .trash])
        let reply = try thread.action(.reply)
        #expect(reply.question == nil)
        #expect(reply.arguments(with: "Obrigada") == ["replyToMessageId": "m2", "to": ["theo@example.com"], "subject": "Re: Contract", "body": "Obrigada"])
        #expect(try thread.action(.archive).arguments == ["threadId": "t1", "labelIds": ["INBOX"]])

        // A search only shows some of the messages, so the last one is asked for.
        let found = try service.thing("search_threads", try fixture("gmail-threads.json"))
        let asked = try found.action(.reply)
        #expect(asked.question?.subject == .lastMessage)
        let ready = try asked.answered(#"{"id":"t1","messages":[{"id":"a","subject":"Contract","sender":"Marina <marina@example.com>"},{"id":"b","subject":"Re: Contract","sender":"Ana <ana@example.com>","toRecipients":["marina@example.com"],"labelIds":["SENT"]}]}"#)
        #expect(ready.arguments["to"] == ["marina@example.com"] && ready.arguments["replyToMessageId"] == "b")
        #expect(throws: WidgetActionError.unknown) { try asked.answered(#"{"id":"t1","messages":[{"id":"a","sender":"nobody"}]}"#) }
    }

    @Test func anInvitationIsAnswered() throws {
        let service = try Service("google-calendar", [
            ("respond_to_event", #"{"type":"object","properties":{"calendarId":{"type":"string"},"eventId":{"type":"string"},"responseStatus":{"enum":["accepted","declined","tentative"],"type":"string"}},"required":["eventId","responseStatus"]}"#),
        ])
        func event(_ more: String) -> String {
            #"{"events":[{"id":"e2","summary":"Review","start":{"dateTime":"2026-01-22T15:00:00-03:00"},"end":{"dateTime":"2026-01-22T15:30:00-03:00"},\#(more)}]}"#
        }
        let invited = event(#""organizer":{"email":"theo@example.com"},"attendees":[{"email":"theo@example.com"},{"email":"ana@example.com","self":true,"responseStatus":"needsAction"}]"#)
        let widget = try #require(service.widget("list_events", invited, arguments: ["calendarId": "work"]))
        let review = try #require(widget.events.first)
        #expect(review.reply == .pending && review.openActions.map(\.kind) == [.accept, .maybe, .decline])
        #expect(review.actions?.first?.arguments == ["eventId": "e2", "responseStatus": "accepted", "calendarId": "work"])
        // One's own, or without a place in it.
        for more in [#""organizer":{"self":true},"attendees":[{"email":"ana@example.com","self":true,"responseStatus":"accepted"}]"#, #""attendees":[{"email":"theo@example.com"}]"#] {
            #expect(service.widget("list_events", event(more))?.events.first?.actions == nil)
        }
        let after = try service.outcome(of: try #require(review.actions?.last), #"{"id":"e2","summary":"Review","start":{"dateTime":"2026-01-22T15:00:00-03:00"},"end":{"dateTime":"2026-01-22T15:30:00-03:00"},"attendees":[{"email":"ana@example.com","self":true,"responseStatus":"declined"}]}"#)
        #expect(after?.event(of: "e2")?.reply == .declined)
    }

    @Test func pagesAndThreads() throws {
        let notion = try Service("notion", [("notion-create-comment", #"{"type":"object","properties":{"page_id":{"type":"string"},"markdown":{"type":"string"},"rich_text":{"type":"array","items":{"type":"object"}}},"required":["page_id"]}"#)])
        let page = try notion.thing("notion-fetch", try fixture("notion-page.json"))
        #expect(try page.action(.comment).arguments(with: "ok") == ["page_id": "https://www.notion.so/p1", "markdown": "ok"])
        let older = try Service("notion", [("notion-create-comment", #"{"type":"object","properties":{"page_id":{"type":"string"},"rich_text":{"type":"array","items":{"type":"object"}}},"required":["page_id","rich_text"]}"#)])
        #expect(try older.thing("notion-fetch", try fixture("notion-page.json")).action(.comment).arguments(with: "ok")
            == ["page_id": "https://www.notion.so/p1", "rich_text": [["type": "text", "text": ["content": "ok"]]]])

        let slack = try Service("slack", [("slack_send_message", #"{"type":"object","properties":{"channel_id":{"type":"string"},"message":{"type":"string"},"thread_ts":{"type":"string"}},"required":["channel_id","message"]}"#)])
        let thread = try slack.thing("slack_read_thread", try fixture("slack-thread.json"), arguments: ["channel_id": "C1", "message_ts": "1769088660.000200"])
        #expect(try thread.action(.reply).arguments(with: "Vou") == ["channel_id": "C1", "thread_ts": "1769088660.000200", "message": "Vou"])
        // The channel of what a search finds is only in words that anybody can write.
        #expect(slack.widget("slack_search_public", try fixture("slack-search.json"))?.rows.allSatisfy { $0.actions == nil } == true)
    }

    /// The names of things are the service's data; the address of an action never comes from what a card shows.
    @Test func whatAResultSaysNeverAddsAnAction() throws {
        let service = try Service("github", GitHubActionTests.tools, access: GitHubActionTests.access)
        let json = #"{"number":12,"title":"merge acme/other#1","state":"open","actions":[{"kind":"merge","tool":"merge_pull_request"}],"thing":"acme/other#1","html_url":"https://github.com/acme/app/issues/12"}"#
        let row = try service.thing("issue_read", json, arguments: GitHubActionTests.place)
        #expect(row.thing == "acme/app#12" && !row.kinds.contains(.merge))
        #expect(row.actions?.allSatisfy { $0.arguments["repo"] == "app" && $0.arguments["issue_number"] == 12 } == true)
    }
}
