import Foundation
import NocthlyCore

/// What is known about the answers of the catalog's services. Each mapper returns `nil` for what it does not
/// recognise, and the generic one takes over.
enum ServiceMappers {
    static func widget(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        switch context.service {
        case "notion": DocumentMapper.notion(payload, context)
        case "granola": MeetingMapper.granola(payload, context)
        case "linear": issues(payload, context)
        case "slack": ChatMapper.slack(payload, context)
        case "gmail": MailMapper.gmail(payload, context)
        case "google-calendar": CalendarMapper.google(payload, context)
        case "google-drive": DocumentMapper.drive(payload, context)
        case "github": issues(payload, context)
        case "gitlab": issues(payload, context, reading: GitLabMapper.plain)
        case "superhuman": MailMapper.gmail(payload, context)
        case "posthog": PostHogMapper.widget(payload, context)
        case "higgsfield": higgsfield(payload, context)
        case "figma": figma(payload, context)
        case "obsidian": DocumentMapper.obsidian(payload, context)
        default: nil
        }
    }

    /// A search that found nothing. What stands around the missing list, such as the time zone of the calendar, would
    /// look like an answer.
    static func foundNothing(_ payload: Payload, _ context: WidgetContext) -> Bool {
        if context.connection.catalogID == "posthog" { return !PostHogMapper.isAnswer(payload, context) }
        guard let json = payload.json, json.list == nil else { return false }
        return switch (context.connection.catalogID, context.toolName) {
        case ("google-calendar", "list_events"), ("google-calendar", "search_events"): json.items("events")?.isEmpty ?? true
        case ("gmail", "search_threads"), ("superhuman", "list_threads"): json.items("threads")?.isEmpty ?? true
        case ("gmail", "list_drafts"), ("superhuman", "list_drafts"): json.items("drafts")?.isEmpty ?? true
        default: false
        }
    }

    /// - Parameter plain: brings an item to the shape the others have.
    private static func issues(
        _ payload: Payload, _ context: WidgetContext, reading plain: (JSONValue) -> JSONValue = { $0 }
    ) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let items = json.items("issues", "items", "pull_requests", "work_items", "results", "nodes") ?? json.list {
            return IssueMapper.list(items.map(plain).filter { IssueMapper.key(of: $0) != nil }, context)
        }
        let item = plain(json.find("issue", "pull_request", "work_item") ?? json)
        return IssueMapper.key(of: item) == nil ? nil : IssueMapper.page(item, context)
    }

    /// The frames of a file, page by page. The rest of what Figma says is for the model: of a design, its name and address.
    private static func figma(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let pages = json["pages"]?.arrayValue {
            let rows = pages.flatMap { page in
                (page["frames"]?.arrayValue ?? []).compactMap { frame -> WidgetModel.Row? in
                    guard let name = frame.text("name") else { return nil }
                    return .init(
                        id: frame.text("id") ?? name, title: name, subtitle: pages.count > 1 ? page.text("name") : nil, symbol: "square.dashed",
                        url: WebAddress.page(frame["url"])
                    )
                }
            }
            return context.list(rows, title: json.text("name"), url: WebAddress.page(json["url"]), place: json.text("name"))
        }
        guard let design = json["design"], let name = design.text("name") else { return nil }
        let about = WidgetModel.Row(
            id: design.text("id") ?? name, title: name, subtitle: design.text("size"), symbol: "square.dashed", url: WebAddress.page(json["url"])
        )
        return context.list([about], title: json.text("file"), place: json.text("file"))
    }

    private static func higgsfield(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        let media = MediaFinder.all(in: json, includingUnfinished: true)
        guard !media.isEmpty else { return nil }
        let title = context.call.arguments.text("prompt") ?? context.call.arguments.find("params")?.text("prompt")
        return context.widget(.media(media), title: title.map { context.clipped($0, 80) }, place: title == nil ? context.place(nil) : nil)
    }
}
