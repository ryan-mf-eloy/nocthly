import Foundation
import NocthlyCore

/// Issues, tasks and pull requests, from Linear, GitHub, Jira and whoever else has a title with a state.
enum IssueMapper {
    typealias Issue = WidgetModel.Issue

    /// `nil` when most of `items` are something else.
    static func list(_ items: [JSONValue], _ context: WidgetContext) -> WidgetModel? {
        let rows = items.compactMap { row($0, context) }
        guard !rows.isEmpty, rows.count * 2 >= items.count else { return nil }
        let projects = Set(rows.map { project(of: $0) })
        return context.list(rows, place: context.place(projects.count == 1 ? projects.first ?? nil : nil))
    }

    static func page(_ item: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let row = row(item, context), case .issue(let issue)? = row.detail else { return nil }
        let fields = item.find("fields") ?? item
        let text = ["description", "body", "content", "text"].lazy.compactMap { fields.find($0)?.stringValue }.first ?? ""
        return context.page(
            row, text == row.title ? "" : Markup.plainMarkdown(text), title: [issue.key, row.title].compactMap { $0 }.joined(separator: " · "),
            place: issue.project ?? ""
        )
    }

    private static func project(of row: WidgetModel.Row) -> String? {
        if case .issue(let issue)? = row.detail { issue.project } else { nil }
    }

    // MARK: Reading

    /// Something with a title and a state, and with something that only work has: who does it, how urgent it is, its
    /// number.
    static func row(_ item: JSONValue, _ context: WidgetContext) -> WidgetModel.Row? {
        // Jira keeps everything but the key one level below.
        let fields = item.find("fields").flatMap { $0.objectValue == nil ? nil : $0 } ?? item
        guard let title = fields.text("title", "summary", "name", "content"), let state = state(fields, context) else { return nil }
        let key = key(of: item)
        guard key != nil || fields.has("assignee", "assignees", "priority", "dueDate", "due", "labels") else { return nil }
        let isPullRequest = isPullRequest(item)
        let url = page(of: item)
        var issue = Issue(
            key: key, state: state.state, stateName: state.name, colorHex: state.color, priority: priority(fields, context),
            labels: labels(fields), assignees: fields.names("assignees", "assignee").filter { $0.lowercased() != "unassigned" },
            project: repository(of: item) ?? (fields.text("project") ?? fields.text("team")).map { context.clipped($0, 60) },
            due: context.date(fields.find("dueDate", "due", "dueOn", "deadline")), isPullRequest: isPullRequest
        )
        if isPullRequest { (issue.checks, issue.review) = (checks(item), review(item)) }
        var row = WidgetModel.Row(
            id: key ?? item.text("id") ?? "", title: title, subtitle: subtitle(issue, item), trailing: trailing(issue, item, context),
            symbol: symbol(issue), url: url, detail: .issue(issue)
        )
        context.mark(&row, as: Things.issue(item, key: key, isPullRequest: isPullRequest, context))
        return row
    }

    static func key(of item: JSONValue) -> String? {
        let named = [item.text("identifier"), item.text("key"), item.text("id"), item.text("customId")].compactMap { $0 }
            .first { $0.wholeMatch(of: /[A-Z][A-Z0-9]*-\d+/) != nil }
        return named ?? number(of: item).map { "#\($0)" }
    }

    /// GitLab writes its own as text in some answers.
    static func number(of item: JSONValue) -> Int? {
        item.find("number")?.intValue ?? item.find("iid").flatMap { $0.intValue ?? $0.stringValue.flatMap { Int($0) } }
    }

    static func page(of item: JSONValue) -> URL? {
        // "url" is the address of the API on GitHub, which is no page.
        WebAddress.page(item.find("html_url", "web_url")) ?? GenericMapper.page(item).flatMap { $0.host == "api.github.com" ? nil : $0 }
    }

    static func repository(of item: JSONValue) -> String? {
        if let name = item.find("repository")?.text("full_name", "nameWithOwner", "name") { return name }
        let address = item.text("repository_url") ?? page(of: item)?.absoluteString
        // Everything of a project of GitLab is after a dash, however many groups it is in.
        if let match = address?.firstMatch(of: /^https?:\/\/[^\/\s]+\/([^\s?#]+?)\/-\/(?:merge_requests|issues|work_items|epics)\//) { return String(match.1) }
        guard let match = address?.firstMatch(of: /github\.com\/(?:repos\/)?([^\/\s]+\/[^\/\s]+)/) else { return nil }
        return String(match.1)
    }

    private static func isPullRequest(_ item: JSONValue) -> Bool {
        if item.find("pull_request", "head", "headRefName", "source_branch", "merged_at") != nil || item.has("mergeable", "isDraft", "reviewDecision") {
            return true
        }
        return page(of: item).map { $0.path.contains("/pull/") || $0.path.contains("/merge_requests/") } ?? false
    }

    // MARK: State

    private static func state(_ item: JSONValue, _ context: WidgetContext) -> (state: Issue.State, name: String?, color: String?)? {
        if isPullRequest(item) {
            if item.find("merged")?.boolValue == true || item.find("merged_at") != nil { return (.merged, nil, nil) }
            if item.find("draft", "isDraft")?.boolValue == true { return (.draft, nil, nil) }
        }
        let value = item.find("status", "state", "stateName")
        let name = value?.displayText ?? value?.text("status")
        guard let word = name?.lowercased() else {
            if let done = item.find("completed", "isCompleted", "checked", "done")?.boolValue { return (done ? .done : .todo, nil, nil) }
            if item.find("completedAt") != nil { return (.done, nil, nil) }
            // Todoist only says it of what is done.
            if context.service == "todoist", item.has("projectId") { return (.todo, nil, nil) }
            return item.has("completedAt", "isCompleted", "completed") ? (.todo, nil, nil) : nil
        }
        if isPullRequest(item), let state: Issue.State = ["open": .open, "opened": .open, "closed": .cancelled, "merged": .merged][word] {
            return (state, nil, nil)
        }
        // Repositories only say open and closed.
        if item.find("number", "iid") != nil, let isOpen = ["open": true, "opened": true, "closed": false][word] {
            return (isOpen ? .open : item.text("state_reason") == "not_planned" ? .cancelled : .done, nil, nil)
        }
        let color = value.flatMap { GenericMapper.color($0.text("color")) }
        // What the service calls the kind of state is surer than the name that a team gave it.
        let kind = item.text("statusType", "stateType") ?? value?.text("type") ?? value?.find("statusCategory")?.text("key")
        let named = name.flatMap(Issue.State.init(naming:))
        switch kind?.lowercased() {
        case "triage", "backlog": return (.backlog, name, color)
        case "unstarted", "new": return (.todo, name, color)
        case "started", "indeterminate": return (named == .review ? .review : .started, name, color)
        case "completed", "done": return (.done, name, color)
        case "canceled", "cancelled": return (.cancelled, name, color)
        default:
            if let named { return (named, name, color) }
            // "Waiting for the client" is a state too, when the thing has whatever else an issue has.
            guard key(of: item) != nil || item.has("assignee", "assignees") && item.has("priority", "dueDate", "labels") else { return nil }
            return (.todo, name, color)
        }
    }

    // MARK: The rest

    static func priority(_ item: JSONValue, _ context: WidgetContext) -> Int? {
        guard let value = item.find("priority", "priorityLabel") else { return nil }
        let number = value.intValue ?? value.find("value")?.intValue
        if let number {
            // Todoist counts the other way around.
            if context.service == "todoist" { return (1...4).contains(number) ? [0, 3, 2, 1][number - 1] : nil }
            return (0...4).contains(number) ? number : nil
        }
        let name = (value.find("name", "priority") ?? value).displayText?.lowercased()
        // Its tools say p1 to p4, and p1 is the most urgent.
        if context.service == "todoist", let name { return ["p1": 1, "p2": 2, "p3": 3][name] }
        return switch name {
        case "urgent", "highest", "critical", "blocker", "p0", "urgente": 1
        case "high", "p1", "alta": 2
        case "medium", "normal", "moderate", "p2", "média": 3
        case "low", "lowest", "minor", "trivial", "p3", "p4", "baixa": 4
        case "none", "no priority", "nenhuma": 0
        default: nil
        }
    }

    private static func labels(_ item: JSONValue) -> [WidgetModel.Label] {
        guard let value = item.find("labels", "tags") else { return [] }
        let values = value.list ?? value.items("nodes", "items", "data") ?? [value]
        return values.prefix(8).compactMap { label in
            guard let name = label.displayText else { return nil }
            let color = label.text("color", "colorHex", "tag_fg").flatMap { GenericMapper.color($0.hasPrefix("#") ? $0 : "#" + $0) }
            return .init(String(name.prefix(40)), colorHex: color)
        }
    }

    /// The worst of all the checks: one that failed is what matters.
    private static func checks(_ item: JSONValue) -> Issue.Checks? {
        guard let value = item.find("statusCheckRollup", "check_runs", "checks", "ci_status", "head_pipeline", "pipeline") else { return nil }
        let runs = value.list ?? value.items("nodes", "check_runs", "contexts") ?? [value]
        let results = runs.compactMap { run -> Issue.Checks? in
            switch (run.text("conclusion") ?? run.text("state", "status") ?? run.stringValue)?.lowercased() {
            case "success", "successful", "passed", "neutral", "skipped", "completed": .passed
            case "failure", "failed", "error", "cancelled", "canceled", "timed_out", "action_required": .failed
            case "pending", "queued", "in_progress", "running", "expected", "waiting", "created": .running
            default: nil
            }
        }
        guard !results.isEmpty else { return nil }
        return results.contains(.failed) ? .failed : results.contains(.running) ? .running : .passed
    }

    private static func review(_ item: JSONValue) -> Issue.Review? {
        switch item.text("reviewDecision", "review_status")?.lowercased() {
        case "approved": .approved
        case "changes_requested": .changesRequested
        case "review_required": .waiting
        default: item.find("requested_reviewers", "reviewRequests") == nil ? nil : .waiting
        }
    }

    // MARK: For who shows only text

    private static func subtitle(_ issue: Issue, _ item: JSONValue) -> String? {
        let author = item.find("number") == nil ? nil : item.text("user", "author")
        let parts = [issue.key?.hasPrefix("#") == true ? issue.project : nil, issue.key, issue.stateName, issue.assignees.first ?? author]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private static func trailing(_ issue: Issue, _ item: JSONValue, _ context: WidgetContext) -> String? {
        context.when(item.find("dueDate", "due", "dueOn")) ?? (issue.priority == nil ? context.when(item.find("updated_at", "created_at")) : nil)
    }

    private static func symbol(_ issue: Issue) -> String {
        if issue.isPullRequest { return "arrow.triangle.pull" }
        return switch issue.state {
        case .done, .merged: "checkmark.circle.fill"
        case .cancelled: "xmark.circle"
        case .started, .review: "circle.lefthalf.filled"
        case .open: "smallcircle.filled.circle"
        case .backlog, .todo, .draft: "circle"
        }
    }
}
