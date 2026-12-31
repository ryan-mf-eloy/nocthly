import Foundation
import NocthlyCore

/// Reading what a service answers to an action of a widget: to its question, and to the action itself.
public enum ActionReplies {
    /// The action with what its question brought.
    public static func completed(_ action: WidgetAction, with result: ToolResult, service: String) throws -> WidgetAction {
        guard let question = action.question else { return action }
        guard !result.isError else { throw refusal(result, service: service) }
        let json = Payload(result).json ?? .null
        var action = action
        action.question = nil
        switch question.subject {
        case .person(let path):
            guard let me = json.find("login", "account_id", "accountId")?.stringValue else { throw WidgetActionError.unknown }
            if let others = action.arguments.value(at: path)?.arrayValue {
                action.arguments = action.arguments.setting(.array(others.filter { $0.stringValue != me } + [.string(me)]), at: path)
            } else {
                action.arguments = action.arguments.setting(.string(me), at: path)
            }
        case .otherThan(let author):
            guard json.find("login")?.stringValue?.lowercased() != author.lowercased() else { throw WidgetActionError.isOwn }
        case .choices(let byName):
            guard case .choice(let path, _)? = action.input else { throw WidgetActionError.unknown }
            let options = choices(in: json, byName: byName)
            guard !options.isEmpty else { throw WidgetActionError.unknown }
            action.input = .choice(argument: path, options: options)
        case .lastMessage:
            let facts = Things.answer(to: (json.find("thread") ?? json).items("messages") ?? [])
            guard let message = facts[.message], let people = facts[.recipients], let subject = facts[.subject] else { throw WidgetActionError.unknown }
            action.arguments = action.arguments.setting(message, at: "replyToMessageId").setting(people, at: "to").setting(subject, at: "subject")
        case .newestMessage(let path):
            guard let last = (json.find("thread") ?? json).items("messages")?.last?.find("message_id", "id")?.stringValue else { throw WidgetActionError.unknown }
            action.arguments = action.arguments.setting(.string(last), at: path)
        case .failedRun(let path):
            let runs = json.items("check_runs", "checks") ?? json.list ?? []
            guard let run = failedRun(among: runs) else { throw runs.contains(where: hasFailed) ? WidgetActionError.unknown : .nothingFailed }
            action.arguments = action.arguments.setting(.int(run), at: path)
        case .head(let path):
            guard let head = (json.find("head")?.find("sha") ?? json.find("diffHeadSha"))?.stringValue else { throw WidgetActionError.unknown }
            action.arguments = action.arguments.setting(.string(head), at: path)
        }
        return action
    }

    /// The thing after the action, when the answer shows it.
    /// - Throws: when the service did not do it, whether it calls that an error or not.
    public static func outcome(of action: WidgetAction, _ result: ToolResult, tool: ToolDescriptor?, connection: ConnectionConfig) throws -> WidgetModel? {
        let payload = Payload(result)
        let json = payload.json
        if json?.text("status") == "awaiting_user_submission" || payload.text.contains("awaiting_user_submission") { throw WidgetActionError.needsBrowser }
        guard !result.isError else { throw refusal(result, service: connection.name) }
        if let json {
            // Those that take several things at a time only say of each whether it worked.
            if let failure = (json.items("failures") ?? json.items("failed"))?.first {
                throw WidgetActionError.refused(said(failure.text("error", "reason", "message", "errors") ?? "", by: connection.name))
            }
            if json.find("merged", "success", "ok")?.boolValue == false {
                throw WidgetActionError.refused(said(json.text("message", "error") ?? "", by: connection.name))
            }
        }
        guard let tool else { return nil }
        let call = ToolCall(id: "", name: tool.name, arguments: action.arguments)
        let made = WidgetMapper.widget(call: call, tool: tool, result: result, connection: connection, showsApps: false)
        guard let made, made.row(of: action.thing) != nil || made.event(of: action.thing) != nil else { return nil }
        return made
    }

    // MARK: Reading

    private static func choices(in json: JSONValue, byName: Bool) -> [WidgetAction.Option] {
        let values = json.items("transitions", "available_statuses", "statuses", "states", "issue_statuses", "nodes", "items")
            ?? json.find("task")?.items("available_statuses", "statuses") ?? json.list ?? []
        var seen: Set<String> = []
        return values.prefix(40).compactMap { value in
            guard value.find("isAvailable")?.boolValue != false else { return nil }
            // A transition of Jira leads to a state, and the state is what people know.
            let title = value.find("to")?.text("name") ?? value.stringValue ?? value.text("name", "status", "title")
            guard let title, let id = byName ? title : value["id"]?.stringValue ?? value["id"]?.intValue.map(String.init),
                seen.insert(id).inserted
            else { return nil }
            return WidgetAction.Option(id: id, title: title)
        }
    }

    /// From the address of a check that failed, e.g. `https://github.com/acme/app/actions/runs/123/job/456`.
    private static func failedRun(among runs: [JSONValue]) -> Int? {
        runs.lazy.filter(hasFailed).compactMap { run in
            [run["details_url"], run["html_url"]].lazy.compactMap { $0?.stringValue?.firstMatch(of: /\/actions\/runs\/(\d+)/) }.first.flatMap { Int($0.1) }
        }.first
    }

    private static func hasFailed(_ run: JSONValue) -> Bool {
        ["failure", "timed_out", "cancelled", "action_required", "startup_failure"].contains(run.text("conclusion")?.lowercased())
    }

    // MARK: Refusals

    private static func refusal(_ result: ToolResult, service: String) -> WidgetActionError {
        let payload = Payload(result)
        let words = payload.json.flatMap { $0.text("message", "error", "detail", "errorMessages") } ?? payload.text
        return .refused(said(words, by: service))
    }

    private static func said(_ words: String, by service: String) -> String {
        let line = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? L("\(service) não disse por quê.", "\(service) did not say why.") : String(line.prefix(240))
    }
}
