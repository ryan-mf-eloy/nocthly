import Foundation
import NocthlyCore

/// What is known about the answers of the catalog's services. Each mapper returns `nil` for what it does not
/// recognise, and the generic one takes over.
enum ServiceMappers {
    static func widget(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        switch context.connection.catalogID {
        case "notion": DocumentMapper.notion(payload, context)
        case "granola": MeetingMapper.granola(payload, context)
        case "linear": issues(payload, context)
        case "slack": ChatMapper.slack(payload, context)
        case "gmail": MailMapper.gmail(payload, context)
        case "google-calendar": CalendarMapper.google(payload, context)
        case "google-drive": DocumentMapper.drive(payload, context)
        case "github": issues(payload, context)
        case "higgsfield": higgsfield(payload, context)
        case "obsidian": DocumentMapper.obsidian(payload, context)
        default: nil
        }
    }

    /// A search that found nothing. What stands around the missing list, such as the time zone of the calendar, would
    /// look like an answer.
    static func foundNothing(_ payload: Payload, _ context: WidgetContext) -> Bool {
        guard let json = payload.json, json.list == nil else { return false }
        return switch (context.connection.catalogID, context.toolName) {
        case ("google-calendar", "list_events"), ("google-calendar", "search_events"): json.items("events")?.isEmpty ?? true
        case ("gmail", "search_threads"): json.items("threads")?.isEmpty ?? true
        case ("gmail", "list_drafts"): json.items("drafts")?.isEmpty ?? true
        default: false
        }
    }

    private static func issues(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let items = json.items("issues", "items", "pull_requests", "results", "nodes") ?? json.list {
            return IssueMapper.list(items.filter { IssueMapper.key(of: $0) != nil }, context)
        }
        let item = json.find("issue", "pull_request") ?? json
        return IssueMapper.key(of: item) == nil ? nil : IssueMapper.page(item, context)
    }

    private static func higgsfield(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        let media = MediaFinder.all(in: json, includingUnfinished: true)
        guard !media.isEmpty else { return nil }
        let title = context.call.arguments.text("prompt") ?? context.call.arguments.find("params")?.text("prompt")
        return context.widget(.media(media), title: title.map { context.clipped($0, 80) }, place: title == nil ? context.place(nil) : nil)
    }
}
