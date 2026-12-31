import Foundation
import NocthlyCore

/// What identifies a thing at its service, read from the data of the result.
struct Thing: Sendable {
    enum Kind: Sendable { case pullRequest, issue, mail, event, page, message }
    enum Fact: Sendable {
        case owner, repository, number, head, author, assignees
        case id, team, site, workspace
        case message, recipients, subject
        case calendar, channel, thread
        /// The mailbox the call was about, where one sign-in has several.
        case mailbox
    }

    var kind: Kind
    /// See `WidgetAction.thing` and `WidgetAction.name`.
    var id: String
    var name: String?
    var facts: [Fact: JSONValue]
    /// The ways to merge that the repository has, when it says so.
    var merges: Set<String>?
    /// What the result itself says there is no use for.
    var useless: Set<WidgetAction.Kind> = []
}

/// One way to do something to a kind of thing: the tool, and what goes in each of its arguments.
struct ActionRule: Sendable {
    enum Value: Sendable {
        case fixed(JSONValue)
        /// Without it there is no action.
        case fact(Thing.Fact)
        /// Without it, the question brings it. Without a question, there is no action.
        case asked(Thing.Fact)
        /// Left out when it is not known.
        case known(Thing.Fact)
    }

    enum Said: Sendable {
        case text(String, isRequired: Bool = true)
        /// Without options, the question brings them.
        case choice(String, [String] = [])
    }

    enum Subject: Sendable { case person, author, choices, choicesByName, lastMessage, failedRun(String), head(String), newestMessage(String) }

    struct Asks: Sendable {
        var subject: Subject
        var tools: [String]
        var arguments: KeyValuePairs<String, Value> = [:]
    }

    var kind: WidgetAction.Kind
    /// What the server may call the tool, today's name first.
    var tools: [String]
    /// By the names the argument may have: `commentBody|body`. One that ends in `?` is left out where the tool lacks it.
    var arguments: KeyValuePairs<String, Value>
    var said: Said?
    var asks: Asks?
}

extension ActionRule {
    /// What each service of the catalogue lets a person do to its things, the likeliest first. Names come from the vendors'
    /// pages and count for nothing by themselves: the server must have the tool, and its schema must take the arguments.
    static func all(for service: String?, _ kind: Thing.Kind) -> [ActionRule] {
        switch (service, kind) {
        case ("github", .pullRequest): pullRequest
        case ("github", .issue): gitHubIssue
        case ("gitlab", .pullRequest): mergeRequest
        case ("gitlab", .issue): workItem
        case ("linear", .issue): linear
        case ("atlassian", .issue): jira
        case ("clickup", .issue): clickUp
        case ("todoist", .issue): todoist
        case ("asana", .issue): asana
        case ("gmail", .mail): gmail
        case ("superhuman", .mail): superhuman
        case ("google-calendar", .event): googleCalendar
        case ("notion", .page): notion
        case ("slack", .message): slack
        default: []
        }
    }

    // MARK: GitHub

    private static let repository: KeyValuePairs<String, Value> = ["owner": .fact(.owner), "repo": .fact(.repository)]
    private static let isAuthor = Asks(subject: .author, tools: ["get_me"])

    private static let pullRequest: [ActionRule] = [
        ActionRule(kind: .rerun, tools: ["actions_run_trigger"], arguments: [
            "method": .fixed("rerun_failed_jobs"), "owner": .fact(.owner), "repo": .fact(.repository),
        ], asks: Asks(subject: .failedRun("run_id"), tools: ["pull_request_read"], arguments: [
            "method": .fixed("get_check_runs"), "owner": .fact(.owner), "repo": .fact(.repository), "pullNumber": .fact(.number),
        ])),
        ActionRule(kind: .approve, tools: ["pull_request_review_write"], arguments: [
            "method": .fixed("create"), "event": .fixed("APPROVE"), "owner": .fact(.owner), "repo": .fact(.repository),
            "pullNumber": .fact(.number), "commitID?": .known(.head),
        ], said: .text("body", isRequired: false), asks: isAuthor),
        // What was seen is what goes in: GitHub refuses when somebody pushed meanwhile.
        ActionRule(kind: .merge, tools: ["merge_pull_request"], arguments: [
            "owner": .fact(.owner), "repo": .fact(.repository), "pullNumber": .fact(.number), "expectedHeadSha": .asked(.head),
        ], said: .choice("merge_method", ["squash", "merge", "rebase"]), asks: Asks(subject: .head("expectedHeadSha"), tools: ["pull_request_read"], arguments: [
            "method": .fixed("get"), "owner": .fact(.owner), "repo": .fact(.repository), "pullNumber": .fact(.number),
        ])),
        ActionRule(kind: .comment, tools: ["add_issue_comment"], arguments: [
            "owner": .fact(.owner), "repo": .fact(.repository), "issue_number": .fact(.number),
        ], said: .text("body")),
        ActionRule(kind: .requestChanges, tools: ["pull_request_review_write"], arguments: [
            "method": .fixed("create"), "event": .fixed("REQUEST_CHANGES"), "owner": .fact(.owner), "repo": .fact(.repository),
            "pullNumber": .fact(.number), "commitID?": .known(.head),
        ], said: .text("body"), asks: isAuthor),
        ActionRule(kind: .close, tools: ["update_pull_request"], arguments: [
            "owner": .fact(.owner), "repo": .fact(.repository), "pullNumber": .fact(.number), "state": .fixed("closed"),
        ]),
        ActionRule(kind: .reopen, tools: ["update_pull_request"], arguments: [
            "owner": .fact(.owner), "repo": .fact(.repository), "pullNumber": .fact(.number), "state": .fixed("open"),
        ]),
    ]

    private static let gitHubIssue: [ActionRule] = [
        ActionRule(kind: .comment, tools: ["add_issue_comment"], arguments: [
            "owner": .fact(.owner), "repo": .fact(.repository), "issue_number": .fact(.number),
        ], said: .text("body")),
        ActionRule(kind: .close, tools: ["issue_write"], arguments: [
            "method": .fixed("update"), "owner": .fact(.owner), "repo": .fact(.repository), "issue_number": .fact(.number),
            "state": .fixed("closed"), "state_reason?": .fixed("completed"),
        ]),
        ActionRule(kind: .reopen, tools: ["issue_write"], arguments: [
            "method": .fixed("update"), "owner": .fact(.owner), "repo": .fact(.repository), "issue_number": .fact(.number),
            "state": .fixed("open"),
        ]),
        // The list replaces the one that is there.
        ActionRule(kind: .assignToMe, tools: ["issue_write"], arguments: [
            "method": .fixed("update"), "owner": .fact(.owner), "repo": .fact(.repository), "issue_number": .fact(.number),
            "assignees": .fact(.assignees),
        ], asks: Asks(subject: .person, tools: ["get_me"])),
    ]

    // MARK: GitLab

    /// https://docs.gitlab.com/user/model_context_protocol/mcp_server_tools/
    private static let mergeRequest: [ActionRule] = [
        ActionRule(kind: .approve, tools: ["save_merge_request_review"], arguments: [
            "method": .fixed("approve"), "project_id": .fact(.repository), "merge_request_iid": .fact(.number), "sha?": .known(.head),
        ]),
        // GitLab refuses when somebody pushed meanwhile, and the project says how it merges.
        ActionRule(kind: .merge, tools: ["accept_merge_request"], arguments: [
            "project_id": .fact(.repository), "merge_request_iid": .fact(.number), "sha": .asked(.head),
        ], asks: Asks(subject: .head("sha"), tools: ["get_merge_request"], arguments: [
            "project_id": .fact(.repository), "merge_request_iid": .fact(.number),
        ])),
        ActionRule(kind: .comment, tools: ["save_note"], arguments: [
            "method": .fixed("create_note"), "project_id": .fact(.repository), "merge_request_iid": .fact(.number),
        ], said: .text("body")),
    ] + [("close", WidgetAction.Kind.close), ("reopen", .reopen)].map { event, kind in
        ActionRule(kind: kind, tools: ["save_merge_request"], arguments: [
            "project_id": .fact(.repository), "merge_request_iid": .fact(.number), "state_event": .fixed(.string(event)),
        ])
    }

    private static let workItem: [ActionRule] = [
        ActionRule(kind: .comment, tools: ["save_note"], arguments: [
            "method": .fixed("create_note"), "project_id": .fact(.repository), "work_item_iid": .fact(.number),
        ], said: .text("body")),
    ] + [("closed", WidgetAction.Kind.close), ("opened", .reopen)].map { state, kind in
        ActionRule(kind: kind, tools: ["save_work_item"], arguments: [
            "project_id": .fact(.repository), "work_item_iid": .fact(.number), "state": .fixed(.string(state)),
        ])
    }

    // MARK: Work

    private static let linear: [ActionRule] = [
        ActionRule(
            kind: .setStatus, tools: ["save_issue", "update_issue"], arguments: ["id": .fact(.id)], said: .choice("state"),
            asks: Asks(subject: .choices, tools: ["list_issue_statuses"], arguments: ["team": .fact(.team)])
        ),
        ActionRule(kind: .comment, tools: ["save_comment", "create_comment"], arguments: ["issueId": .fact(.id)], said: .text("body")),
        ActionRule(kind: .assignToMe, tools: ["save_issue", "update_issue"], arguments: ["id": .fact(.id), "assignee": .fixed("me")]),
    ]

    private static let jira: [ActionRule] = [
        ActionRule(
            kind: .setStatus, tools: ["transitionJiraIssue"], arguments: ["cloudId": .fact(.site), "issueIdOrKey": .fact(.id)],
            said: .choice("transition.id|transitionId"),
            asks: Asks(subject: .choices, tools: ["listJiraIssueTransitions", "getTransitionsForJiraIssue"], arguments: [
                "cloudId": .fact(.site), "issueIdOrKey": .fact(.id),
            ])
        ),
        ActionRule(kind: .comment, tools: ["addOrEditJiraIssueComment", "addCommentToJiraIssue"], arguments: [
            "cloudId": .fact(.site), "issueIdOrKey": .fact(.id), "contentFormat?": .fixed("markdown"),
        ], said: .text("commentBody|body")),
        ActionRule(kind: .assignToMe, tools: ["editJiraIssue"], arguments: [
            "cloudId": .fact(.site), "issueIdOrKey": .fact(.id), "fields": .fixed(["assignee": [:]]),
        ], asks: Asks(subject: .person, tools: ["atlassianUserInfo"])),
    ]

    private static let clickUp: [ActionRule] = [
        ActionRule(kind: .setStatus, tools: ["clickup_update_task"], arguments: [
            "task_id": .fact(.id), "workspace_id?": .known(.workspace),
        ], said: .choice("status"), asks: Asks(subject: .choicesByName, tools: ["clickup_get_task"], arguments: [
            "task_id": .fact(.id), "expand_statuses": .fixed(true), "workspace_id?": .known(.workspace),
        ])),
        ActionRule(kind: .comment, tools: ["clickup_create_task_comment"], arguments: [
            "task_id": .fact(.id), "workspace_id?": .known(.workspace),
        ], said: .text("comment_text")),
        ActionRule(kind: .comment, tools: ["clickup_create_comment"], arguments: [
            "entity_type": .fixed("task"), "entity_id": .fact(.id), "workspace_id?": .known(.workspace),
        ], said: .text("comment_text")),
        // Those who already do it, and the person.
        ActionRule(kind: .assignToMe, tools: ["clickup_update_task"], arguments: [
            "task_id": .fact(.id), "assignees": .fact(.assignees), "workspace_id?": .known(.workspace),
        ]),
    ]

    private static let todoist: [ActionRule] = [
        ActionRule(kind: .close, tools: ["complete-tasks"], arguments: ["ids.0": .fact(.id)]),
        ActionRule(kind: .comment, tools: ["add-comments"], arguments: ["comments.0.taskId": .fact(.id)], said: .text("comments.0.content")),
        ActionRule(kind: .reopen, tools: ["uncomplete-tasks"], arguments: ["ids.0": .fact(.id)]),
        ActionRule(kind: .assignToMe, tools: ["update-tasks"], arguments: [
            "tasks.0.id": .fact(.id), "tasks.0.responsibleUser": .fixed("me"),
        ]),
    ]

    private static let asana: [ActionRule] = [
        ActionRule(kind: .close, tools: ["update_tasks"], arguments: ["tasks.0.task": .fact(.id), "tasks.0.completed": .fixed(true)]),
        ActionRule(kind: .comment, tools: ["add_comment"], arguments: ["task_id": .fact(.id)], said: .text("text")),
        ActionRule(kind: .reopen, tools: ["update_tasks"], arguments: ["tasks.0.task": .fact(.id), "tasks.0.completed": .fixed(false)]),
        ActionRule(kind: .assignToMe, tools: ["update_tasks"], arguments: ["tasks.0.task": .fact(.id), "tasks.0.assignee": .fixed("me")]),
    ]

    // MARK: Mail, calendar, pages and chat

    private static let gmail: [ActionRule] = [
        // A draft: what goes out is sent by the person, in Gmail.
        ActionRule(kind: .reply, tools: ["create_draft"], arguments: [
            "replyToMessageId": .asked(.message), "to": .asked(.recipients), "subject": .asked(.subject),
        ], said: .text("body"), asks: Asks(subject: .lastMessage, tools: ["get_thread"], arguments: [
            "threadId": .fact(.id), "messageFormat?": .fixed("MINIMAL"),
        ])),
        ActionRule(kind: .archive, tools: ["unlabel_thread"], arguments: ["threadId": .fact(.id), "labelIds": .fixed(["INBOX"])]),
        ActionRule(kind: .trash, tools: ["trash_thread"], arguments: ["threadId": .fact(.id)]),
    ]

    /// Archiving is what Superhuman calls done, and it wants to know which message was the last one seen.
    private static let superhuman: [ActionRule] = [
        ActionRule(
            kind: .archive, tools: ["update_thread"], arguments: ["thread_id": .fact(.id), "mark_done": .fixed(true), "acting_email?": .known(.mailbox)],
            asks: Asks(subject: .newestMessage("last_message_id"), tools: ["get_thread"], arguments: [
                "thread_id": .fact(.id), "acting_email?": .known(.mailbox), "message_limit?": .fixed(2), "include_comments?": .fixed(false), "include_drafts?": .fixed(false),
            ])
        ),
        ActionRule(kind: .trash, tools: ["trash_thread"], arguments: ["thread_id": .fact(.id), "acting_email?": .known(.mailbox)]),
    ]

    private static let googleCalendar: [ActionRule] = [("accepted", WidgetAction.Kind.accept), ("tentative", .maybe), ("declined", .decline)]
        .map { answer, kind in
            ActionRule(kind: kind, tools: ["respond_to_event"], arguments: [
                "eventId": .fact(.id), "responseStatus": .fixed(.string(answer)), "calendarId?": .known(.calendar),
            ])
        }

    private static let notion: [ActionRule] = [
        ActionRule(
            kind: .comment, tools: ["notion-create-comment"], arguments: ["page_id": .fact(.id)],
            said: .text("markdown|rich_text.0.text.content")
        ),
    ]

    private static let slack: [ActionRule] = [
        ActionRule(
            kind: .reply, tools: ["slack_send_message"], arguments: ["channel_id": .fact(.channel), "thread_ts": .fact(.thread)],
            said: .text("message|text")
        ),
    ]
}

// MARK: Against the server

extension ActionRule {
    /// The action as this server takes it, or `nil` when it does not.
    /// - Parameter tools: those of the connection that may be used now, by the server's names.
    func action(on thing: Thing, tools live: [String: ToolDescriptor], connection: ConnectionConfig) -> WidgetAction? {
        guard !thing.useless.contains(kind) else { return nil }
        if case .author? = asks?.subject, let author = thing.facts[.author]?.stringValue, let account = connection.account,
            account.lowercased().drop(while: { $0 == "@" }) == author.lowercased() {
            return nil
        }
        return tools.lazy.compactMap { name in live[name].flatMap { action(on: thing, with: $0, named: name, tools: live, connection) } }.first
    }

    private func action(
        on thing: Thing, with tool: ToolDescriptor, named name: String, tools live: [String: ToolDescriptor], _ connection: ConnectionConfig
    ) -> WidgetAction? {
        let shape = ToolShape(schema: tool.inputSchema)
        guard var (filled, isMissing) = Self.filled(arguments, with: thing, shape) else { return nil }
        var input: WidgetAction.Input?
        switch said {
        case .text(let names, let isRequired)?:
            guard let path = shape.path(names), shape.accepts("text", at: path) else { return nil }
            input = .text(argument: path, isRequired: isRequired)
            if path.hasPrefix("rich_text.") { filled = filled.setting("text", at: "rich_text.0.type") }
        case .choice(let names, let values)?:
            guard let path = shape.path(names) else { return nil }
            let options = values.filter { shape.accepts(.string($0), at: path) && thing.merges?.contains($0) != false }
            guard values.isEmpty || !options.isEmpty else { return nil }
            input = .choice(argument: path, options: options.map { WidgetAction.Option(id: $0, title: $0) })
        case nil: break
        }
        var question: WidgetAction.Question?
        if let asks {
            (question, isMissing) = (asks.question(on: thing, tools: live), isMissing || asks.isAlwaysNeeded)
            if case .lastMessage = asks.subject, !isMissing { question = nil }
            if case .head = asks.subject, !isMissing { question = nil }
        }
        guard !isMissing || question != nil else { return nil }
        guard shape.isComplete(filled, besides: input, question) else { return nil }
        // GitHub answers a host that can show forms with one instead of doing it. This is what its own form sends when the
        // person confirms there, and here the person confirms too.
        if connection.catalogID == "github", tool.appResourceURI != nil { filled = filled.setting(true, at: "_ui_submitted") }
        return WidgetAction(
            kind: kind, connectionID: connection.id, toolKey: connection.toolKey, tool: name, arguments: filled, input: input, thing: thing.id,
            name: thing.name, question: question
        )
    }

    /// `nil` when something is missing that nobody can bring.
    fileprivate static func filled(
        _ arguments: KeyValuePairs<String, Value>, with thing: Thing, _ shape: ToolShape
    ) -> (arguments: JSONValue, isMissing: Bool)? {
        var filled: JSONValue = [:]
        var isMissing = false
        for (names, value) in arguments {
            let isOptional = names.hasSuffix("?")
            guard let path = shape.path(isOptional ? String(names.dropLast()) : names) else {
                if isOptional { continue }
                return nil
            }
            let known: JSONValue?
            switch value {
            case .fixed(let value): known = value
            case .fact(let fact):
                guard let value = thing.facts[fact] else { return nil }
                known = value
            case .asked(let fact):
                known = thing.facts[fact]
                if known == nil { isMissing = true }
            case .known(let fact): known = thing.facts[fact]
            }
            guard let known else { continue }
            guard let taken = shape.taken(known, at: path) else {
                if isOptional { continue }
                return nil
            }
            filled = filled.setting(taken, at: path)
        }
        return (filled, isMissing)
    }
}

extension ActionRule.Asks {
    /// Whether nothing the result says could take its place.
    fileprivate var isAlwaysNeeded: Bool {
        switch subject {
        case .person, .choices, .choicesByName, .failedRun, .newestMessage: true
        // Without an answer the service decides about that itself.
        case .author, .lastMessage, .head: false
        }
    }

    fileprivate func question(on thing: Thing, tools live: [String: ToolDescriptor]) -> WidgetAction.Question? {
        let subject: WidgetAction.Question.Subject
        switch self.subject {
        case .person: subject = .person(argument: tools == ["get_me"] ? "assignees" : "fields.assignee.id")
        case .author:
            guard let author = thing.facts[.author]?.stringValue else { return nil }
            subject = .otherThan(author)
        case .choices: subject = .choices(byName: false)
        case .choicesByName: subject = .choices(byName: true)
        case .lastMessage: subject = .lastMessage
        case .failedRun(let argument): subject = .failedRun(argument: argument)
        case .head(let argument): subject = .head(argument: argument)
        case .newestMessage(let argument): subject = .newestMessage(argument: argument)
        }
        for name in tools {
            guard let tool = live[name], tool.access == .read else { continue }
            let shape = ToolShape(schema: tool.inputSchema)
            guard let (filled, isMissing) = ActionRule.filled(arguments, with: thing, shape), !isMissing, shape.isComplete(filled) else { continue }
            return .init(tool: name, arguments: filled, subject: subject)
        }
        return nil
    }
}

/// What a tool says it takes. What a schema leaves open passes, and what it does not have never does.
struct ToolShape {
    var schema: JSONValue

    /// The first of `a|b.c` that the tool has.
    func path(_ names: String) -> String? {
        names.split(separator: "|").map(String.init).first { part(at: $0) != nil }
    }

    func accepts(_ value: JSONValue, at path: String) -> Bool { taken(value, at: path) != nil }

    /// The value as the argument takes it: some servers want a number as text, and others text as a number.
    func taken(_ value: JSONValue, at path: String) -> JSONValue? {
        guard let part = part(at: path) else { return nil }
        if let allowed = part["enum"]?.arrayValue, !allowed.contains(value) { return nil }
        let types = part["type"].flatMap { $0.stringValue.map { [$0] } ?? $0.arrayValue?.compactMap(\.stringValue) } ?? []
        guard !types.isEmpty else { return value }
        switch value {
        case .string(let text):
            if types.contains("string") { return value }
            return types.contains("number") || types.contains("integer") ? Int(text).map { .int($0) } : nil
        case .int(let number):
            if types.contains("number") || types.contains("integer") { return value }
            return types.contains("string") ? .string(String(number)) : nil
        case .bool: return types.contains("boolean") ? value : nil
        case .array: return types.contains("array") ? value : nil
        case .object: return types.contains("object") ? value : nil
        case .double, .null: return nil
        }
    }

    /// Whether nothing the tool requires is missing. What the person says and what the question brings are on their way.
    func isComplete(_ arguments: JSONValue, besides input: WidgetAction.Input? = nil, _ question: WidgetAction.Question? = nil) -> Bool {
        var coming: Set<String> = []
        switch input {
        case .text(let path, _)?, .choice(let path, _)?: coming.insert(root(of: path))
        case nil: break
        }
        switch question?.subject {
        case .person(let path)?, .failedRun(let path)?, .head(let path)?, .newestMessage(let path)?:
            guard part(at: root(of: path)) != nil else { return false }
            coming.insert(root(of: path))
        case .lastMessage?: coming.formUnion(["replyToMessageId", "to", "subject"])
        case .otherThan?, .choices?, nil: break
        }
        return (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue).allSatisfy { arguments[$0] != nil || coming.contains($0) }
    }

    private func root(of path: String) -> String { path.split(separator: ".").first.map(String.init) ?? path }

    /// The schema of an argument. Past the first step it can be a blank, for a tool that does not describe what is inside.
    private func part(at path: String) -> JSONValue? {
        var part = schema
        for (depth, step) in path.split(separator: ".").enumerated() {
            if Int(step) != nil {
                if let type = part["type"]?.stringValue, type != "array" { return nil }
                part = part["items"] ?? [:]
            } else if let properties = part["properties"]?.objectValue {
                guard let next = properties[String(step)] else { return nil }
                part = next
            } else {
                if depth == 0 { return nil }
                if let type = part["type"]?.stringValue, type != "object" { return nil }
                part = [:]
            }
        }
        return part
    }
}
