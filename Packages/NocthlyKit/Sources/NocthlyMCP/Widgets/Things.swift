import Foundation
import NocthlyCore

extension WidgetContext {
    /// Which of the services with rules this is. One that the catalogue does not have is known by its own address.
    var service: String? {
        if let id = connection.catalogID { return id }
        guard case .http(let url) = connection.transport else { return nil }
        guard url.scheme == "https" else { return nil }
        if url.host()?.lowercased() == "mcp.asana.com" { return "asana" }
        // A GitLab of one's own is at an address of its own, always with the same path.
        return url.path.hasSuffix("/api/v4/mcp") ? "gitlab" : nil
    }

    func actions(on thing: Thing) -> [WidgetAction] {
        // Two ways of saying the same thing are one action.
        ActionRule.all(for: service, thing.kind).reduce(into: []) { found, rule in
            guard !found.contains(where: { $0.kind == rule.kind }) else { return }
            if let action = rule.action(on: thing, tools: tools, connection: connection) { found.append(action) }
        }
    }

    func mark(_ row: inout WidgetModel.Row, as thing: Thing?) {
        guard let thing else { return }
        row.thing = thing.id
        let actions = actions(on: thing)
        row.actions = actions.isEmpty ? nil : actions
    }
}

/// Finding what identifies each thing. From its own data, or from the call that brought it: never from what a widget shows.
enum Things {
    // MARK: Work

    static func issue(_ item: JSONValue, key: String?, isPullRequest: Bool, _ context: WidgetContext) -> Thing? {
        switch context.service {
        case "github": gitHub(item, isPullRequest: isPullRequest, context)
        case "gitlab": gitLab(item, isPullRequest: isPullRequest, context)
        case "linear": linear(item)
        case "atlassian": jira(item, context)
        case "clickup": task(item, id: item["id"]?.idText, name: item.text("custom_id"), people: "id", adding: "me", context)
        case "todoist": task(item, id: item["id"]?.idText, context)
        case "asana": task(item, id: item["gid"]?.idText, context)
        default: nil
        }
    }

    private static func gitHub(_ item: JSONValue, isPullRequest: Bool, _ context: WidgetContext) -> Thing? {
        guard let number = item.find("number")?.intValue else { return nil }
        let full = IssueMapper.repository(of: item)?.split(separator: "/").map(String.init) ?? []
        // A list of one repository does not repeat its name.
        guard let owner = full.count == 2 ? full[0] : context.call.arguments["owner"]?.stringValue,
            let repository = full.count == 2 ? full[1] : context.call.arguments["repo"]?.stringValue
        else { return nil }
        let name = "\(owner)/\(repository)#\(number)"
        var thing = Thing(kind: isPullRequest ? .pullRequest : .issue, id: name, name: name, facts: [
            .owner: .string(owner), .repository: .string(repository), .number: .int(number),
        ])
        thing.facts[.head] = item.find("head")?.find("sha")
        thing.facts[.author] = (item.find("user", "author")?.find("login") ?? item.find("user", "author")).flatMap { $0.stringValue == nil ? nil : $0 }
        // A search leaves the list out when nobody has the issue, unless it was asked for without it.
        let isWithNobody = context.toolName == "search_issues" && !item.has("assignees") && context.call.arguments["fields"] == nil
        thing.facts[.assignees] = (isWithNobody ? [] : whole(item) { $0["login"]?.stringValue ?? $0.stringValue }).map { .array($0.map { .string($0) }) }
        // Every check passed, if there are any.
        if item.text("mergeable_state") == "clean" { thing.useless = [.rerun] }
        if let base = item.find("base")?.find("repo") {
            let ways = ["squash": base["allow_squash_merge"], "merge": base["allow_merge_commit"], "rebase": base["allow_rebase_merge"]]
            if ways.values.contains(where: { $0?.boolValue != nil }) { thing.merges = Set(ways.filter { $0.value?.boolValue != false }.keys) }
        }
        return thing
    }

    private static func gitLab(_ item: JSONValue, isPullRequest: Bool, _ context: WidgetContext) -> Thing? {
        guard let number = IssueMapper.number(of: item), let project = IssueMapper.repository(of: item) ?? context.call.arguments["project_id"]?.idText,
            // An epic belongs to a group, and its tools take other arguments.
            !project.hasPrefix("groups/")
        else { return nil }
        let name = project + (isPullRequest ? "!" : "#") + String(number)
        var thing = Thing(kind: isPullRequest ? .pullRequest : .issue, id: name, name: name, facts: [
            .repository: .string(project), .number: .int(number),
        ])
        thing.facts[.head] = item.find("diffHeadSha")
        return thing
    }

    /// Everybody a thing is with, or `nil` when that is not known for sure: a result can have been asked for only some of the
    /// fields. The list is written whole, so whoever is missing from it would lose the thing.
    private static func whole(_ item: JSONValue, _ person: (JSONValue) -> String?) -> [String]? {
        guard item.has("assignees") else { return nil }
        let all = item.items("assignees") ?? [], known = all.compactMap(person)
        return known.count == all.count ? known : nil
    }

    private static func linear(_ item: JSONValue) -> Thing? {
        guard let id = item.text("identifier") ?? item.text("id") else { return nil }
        var thing = Thing(kind: .issue, id: id, name: id, facts: [.id: .string(id)])
        let team = item.find("team")
        thing.facts[.team] = (item.text("teamId") ?? team?.text("id") ?? team?.stringValue ?? team?.text("name")).map { .string($0) }
        return thing
    }

    private static func jira(_ item: JSONValue, _ context: WidgetContext) -> Thing? {
        guard let key = item["key"]?.stringValue, key.wholeMatch(of: /[A-Z][A-Z0-9_]*-\d+/) != nil else { return nil }
        let address = item["self"]?.stringValue ?? ""
        let site = context.call.arguments["cloudId"]?.stringValue
            ?? address.firstMatch(of: /^https:\/\/api\.atlassian\.com\/ex\/jira\/([0-9a-f-]{36})\//).map { String($0.1) }
            ?? address.firstMatch(of: /^https:\/\/([a-z0-9-]+\.atlassian\.net)\//).map { String($0.1) }
        guard let site else { return nil }
        return Thing(kind: .issue, id: "\(site)/\(key)", name: key, facts: [.id: .string(key), .site: .string(site)])
    }

    /// - Parameters:
    ///   - people: the key of a person's id, for a list that has to be sent whole.
    ///   - me: what the service calls whoever is signed in.
    private static func task(
        _ item: JSONValue, id: String?, name: String? = nil, people: String? = nil, adding me: String? = nil, _ context: WidgetContext
    ) -> Thing? {
        guard let id else { return nil }
        var thing = Thing(kind: .issue, id: id, name: name, facts: [.id: .string(id)])
        thing.facts[.workspace] = context.call.arguments["workspace_id"]
        if let people, let me {
            thing.facts[.assignees] = whole(item) { $0[people]?.idText }.map { .array(($0 + [me]).map { .string($0) }) }
        }
        return thing
    }

    // MARK: Mail, calendar, pages and chat

    /// - Parameter messages: all of them, or `nil` when the result may only have some.
    static func mail(thread id: String?, messages: [JSONValue]?, labels: [String]? = nil, _ context: WidgetContext) -> Thing? {
        guard ["gmail", "superhuman"].contains(context.service), let id else { return nil }
        var thing = Thing(kind: .mail, id: id, facts: [.id: .string(id)])
        thing.facts[.mailbox] = context.call.arguments["acting_email"]
        if let messages { thing.facts.merge(answer(to: messages)) { _, new in new } }
        return thing
    }

    /// What an answer to a conversation needs: the last message, who gets it and its subject.
    static func answer(to messages: [JSONValue]) -> [Thing.Fact: JSONValue] {
        guard let last = messages.last, let id = last["id"]?.stringValue else { return [:] }
        // Whoever writes after themselves writes to the same people.
        let isOwn = (last.items("labelIds") ?? []).contains { $0.stringValue == "SENT" }
        let people = isOwn ? last.items("toRecipients")?.compactMap(\.stringValue) ?? [] : [last.text("sender", "from")].compactMap { $0 }
        let addresses = people.compactMap(address)
        guard !addresses.isEmpty else { return [:] }
        let subject = last.text("subject") ?? messages.lazy.compactMap { $0.text("subject") }.first ?? ""
        let isAnswer = subject.prefixMatch(of: /(?:re|res|aw|sv)\s*:/.ignoresCase()) != nil
        return [
            .message: .string(id), .recipients: .array(addresses.map { .string($0) }),
            .subject: .string(isAnswer || subject.isEmpty ? subject : "Re: " + subject),
        ]
    }

    /// `Marina Alves <marina@example.com>` → `marina@example.com`.
    private static func address(_ text: String) -> String? {
        let inside = text.lastIndex(of: "<").map { text[text.index(after: $0)...].prefix { $0 != ">" } } ?? text[...]
        let address = inside.trimmingCharacters(in: .whitespaces)
        return address.wholeMatch(of: /[^\s@<>,;"]+@[^\s@<>,;"]+/) == nil ? nil : address
    }

    static func event(_ item: JSONValue, _ context: WidgetContext) -> Thing? {
        guard context.service == "google-calendar", let id = item["id"]?.stringValue else { return nil }
        var thing = Thing(kind: .event, id: id, facts: [.id: .string(id)])
        thing.facts[.calendar] = context.call.arguments["calendarId"]
        return thing
    }

    static func page(_ address: String?, _ context: WidgetContext) -> Thing? {
        guard context.service == "notion", let address else { return nil }
        return Thing(kind: .page, id: address, facts: [.id: .string(address)])
    }

    /// A message to answer in its thread. Only in a channel that was read by its id: what a search finds says where it is in
    /// the same text that people write.
    /// - Parameter stamp: `nil` for the thread that was read.
    static func message(stamp: String?, _ context: WidgetContext) -> Thing? {
        guard context.service == "slack", let channel = context.call.arguments["channel_id"]?.stringValue,
            let stamp = stamp ?? context.call.arguments.find("message_ts", "thread_ts")?.stringValue,
            stamp.wholeMatch(of: /\d{10}\.\d{6}/) != nil
        else { return nil }
        return Thing(kind: .message, id: "\(channel)/\(stamp)", facts: [.channel: .string(channel), .thread: .string(stamp)])
    }
}

extension JSONValue {
    /// Some services count their things, others name them.
    fileprivate var idText: String? { stringValue ?? intValue.map { String($0) } }
}
