import Foundation
import NocthlyCore

/// What is known about the answers of the catalog's services. Each mapper returns `nil` for what it does not
/// recognise, and the generic one takes over.
enum ServiceMappers {
    static func widget(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        switch context.connection.catalogID {
        case "notion": notion(payload, context)
        case "granola": granola(payload, context)
        case "linear": linear(payload, context)
        case "slack": slack(payload, context)
        case "gmail": gmail(payload, context)
        case "google-calendar": calendar(payload, context)
        case "google-drive": drive(payload, context)
        case "github": github(payload, context)
        case "higgsfield": higgsfield(payload, context)
        default: nil
        }
    }

    // MARK: Notion

    private static func notion(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json {
            if let results = json.items("results", "pages") ?? json.list {
                return context.list(results.filter { $0.objectValue != nil }.enumerated().map { index, item in
                    var row = GenericMapper.row(item, index: index, context)
                    let kind = item.text("type", "object")
                    row.title = item.text("title", "name") ?? L("Sem título", "Untitled")
                    row.subtitle = (item.text("highlight", "snippet", "text") ?? kind).map(plain)
                    row.trailing = context.when(item.find("timestamp", "last_edited_time", "updated_at", "created_time"))
                    row.symbol = symbol(ofNotion: kind)
                    return row
                })
            }
            if let text = json.find("text", "content", "markdown")?.stringValue {
                let title = json.text("title", "name")
                return context.document(notionPage(text), title: title, url: GenericMapper.page(json))
            }
            return nil
        }
        guard payload.text.contains("<page") || payload.text.contains("<content>") else { return nil }
        let page = Markup.elements("page", in: payload.text).first
        return context.document(
            notionPage(payload.text), title: page?.attributes["title"], url: WebAddress.page(page?.attributes["url"])
        )
    }

    /// The page itself, without the envelope that describes where it lives.
    private static func notionPage(_ text: String) -> String {
        if let start = text.range(of: "<content>") {
            let end = text.range(of: "</content>", options: .backwards)?.lowerBound ?? text.endIndex
            return Markup.plainMarkdown(String(text[start.upperBound..<max(start.upperBound, end)]))
        }
        let bare = ["ancestor-path", "properties", "metadata"].reduce(text) { text, name in
            guard let start = text.range(of: "<\(name)>"), let end = text.range(of: "</\(name)>"),
                start.lowerBound < end.lowerBound
            else { return text }
            return text.replacingCharacters(in: start.lowerBound..<end.upperBound, with: "")
        }
        return Markup.plainMarkdown(bare)
    }

    private static func symbol(ofNotion kind: String?) -> String {
        switch kind?.lowercased() {
        case "database", "data_source", "data-source": "tablecells"
        case "user", "person": "person"
        case let kind? where kind.contains("slack") || kind.contains("message"): "bubble.left"
        case let kind? where kind.contains("calendar") || kind.contains("meeting"): "calendar"
        default: "doc.text"
        }
    }

    /// Search highlights mark the words with asterisks or tags.
    private static func plain(_ text: String) -> String {
        Markup.plainMarkdown(text).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: Granola

    private static func granola(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json {
            if let transcript = json.find("transcript", "text") {
                let text = transcript.stringValue ?? transcript.arrayValue.map { lines in
                    lines.compactMap { line in
                        guard let said = line.text("text", "content") else { return nil }
                        return line.text("speaker", "source").map { "**\($0):** \(said)" } ?? said
                    }.joined(separator: "\n\n")
                }
                if let text { return context.document(text, title: json.text("title", "name"), url: GenericMapper.page(json)) }
            }
            guard let meetings = json.items("meetings", "results", "documents", "notes") ?? json.list else {
                return meeting(json, context)
            }
            let known = meetings.filter { $0.objectValue != nil }
            if known.count == 1, let only = meeting(known[0], context) { return only }
            return context.list(known.enumerated().map { index, item in
                var row = GenericMapper.row(item, index: index, context)
                row.subtitle = item.text("participants", "known_participants", "attendees") ?? row.subtitle
                row.trailing = context.when(item.find("meeting_at", "date", "start", "created_at")) ?? row.trailing
                row.symbol = "waveform"
                return row
            })
        }
        let meetings = Markup.elements("meeting", in: payload.text)
        guard !meetings.isEmpty else { return nil }
        if meetings.count == 1, let body = granolaNotes(meetings[0].body) {
            return context.document(
                body, title: meetings[0].attributes["title"], url: WebAddress.page(meetings[0].attributes["url"])
            )
        }
        return context.list(meetings.enumerated().map { index, item in
            let date = item.attributes["date"] ?? item.attributes["meeting_at"]
            return .init(
                id: item.attributes["id"] ?? "\(index)", title: item.attributes["title"] ?? L("Reunião", "Meeting"),
                subtitle: Markup.body("known_participants", in: item.body).map { JSONValue.string($0) }?.displayText,
                trailing: date.map { context.when(.string($0)) ?? $0 }, symbol: "waveform",
                url: WebAddress.page(item.attributes["url"])
            )
        })
    }

    private static func meeting(_ json: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let notes = json.find("summary", "notes", "summary_markdown", "enhanced_notes", "content")?.stringValue,
            notes.count > 80 || notes.contains(where: \.isNewline)
        else { return nil }
        return context.document(Markup.plainMarkdown(notes), title: json.text("title", "name"), url: GenericMapper.page(json))
    }

    private static func granolaNotes(_ body: String) -> String? {
        for name in ["summary", "enhanced_notes", "notes", "private_notes", "transcript"] {
            if let text = Markup.body(name, in: body) { return Markup.plainMarkdown(text) }
        }
        return nil
    }

    // MARK: Linear

    private static func linear(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let issues = json.items("issues", "results", "nodes") ?? json.list {
            let known = issues.filter { isLinearIssue($0) }
            guard !known.isEmpty else { return nil }
            return context.list(known.map { item in
                .init(
                    id: linearKey(item) ?? "", title: item.text("title") ?? "",
                    subtitle: joined(linearKey(item), item.text("status", "state"), item.text("assignee")),
                    trailing: context.when(item.find("dueDate")) ?? priority(item), symbol: symbol(ofLinear: item),
                    url: GenericMapper.page(item)
                )
            })
        }
        let item = json.find("issue") ?? json
        guard isLinearIssue(item) else { return nil }
        return context.fields(
            [
                context.field(L("Estado", "Status"), item.text("status", "state")),
                context.field(L("Prioridade", "Priority"), priority(item)),
                context.field(L("Responsável", "Assignee"), item.text("assignee")),
                context.field(L("Projeto", "Project"), item.text("project")),
                context.field(L("Ciclo", "Cycle"), item.text("cycle")),
                context.field(L("Prazo", "Due date"), context.when(item.find("dueDate"))),
                context.field(L("Etiquetas", "Labels"), item.text("labels")),
                context.field(L("Descrição", "Description"), item.text("description")),
            ],
            title: [linearKey(item), item.text("title")].compactMap { $0 }.joined(separator: " · "),
            url: GenericMapper.page(item)
        )
    }

    private static func isLinearIssue(_ item: JSONValue) -> Bool {
        item.text("title") != nil && linearKey(item) != nil
    }

    private static func linearKey(_ item: JSONValue) -> String? {
        [item.text("identifier"), item.text("id")].compactMap { $0 }
            .first { $0.wholeMatch(of: /[A-Z][A-Z0-9]*-\d+/) != nil }
    }

    private static func priority(_ item: JSONValue) -> String? {
        if let label = item.text("priorityLabel") { return label }
        let priority = item.find("priority")
        switch priority?.intValue ?? priority?.find("value")?.intValue {
        case 0: return nil
        case 1: return L("Urgente", "Urgent")
        case 2: return L("Alta", "High")
        case 3: return L("Média", "Medium")
        case 4: return L("Baixa", "Low")
        default: return priority?.displayText
        }
    }

    private static func symbol(ofLinear item: JSONValue) -> String {
        switch (item.text("statusType") ?? item.text("status", "state"))?.lowercased() {
        case "completed", "done": "checkmark.circle.fill"
        case "canceled", "cancelled", "duplicate": "xmark.circle"
        case "started", "in progress", "in review": "circle.lefthalf.filled"
        default: "circle"
        }
    }

    // MARK: Slack

    private static func slack(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        let channel = context.call.arguments.text("channel_name", "channel")
        if let messages = payload.json?.items("messages", "results", "matches") ?? payload.json?.list {
            return context.thread(messages.compactMap { item in
                guard let text = item.text("text", "content", "message") else { return nil }
                return .init(
                    id: item.text("ts", "message_ts", "id") ?? "",
                    title: item.text("user_name", "username", "real_name", "author", "user", "from") ?? "Slack",
                    subtitle: text, trailing: context.when(item.find("ts", "message_ts", "timestamp", "time")),
                    url: GenericMapper.page(item)
                )
            }, title: channel)
        }
        let text = payload.json?.find("results", "messages", "result", "text")?.stringValue ?? payload.text
        guard !text.isEmpty else { return nil }
        let messages = slackMessages(text, context)
        if !messages.rows.isEmpty { return context.thread(messages.rows, title: messages.channel ?? channel) }
        return nil
    }

    /// Slack answers in Markdown: a block of `Key: value` lines for each message, then its text.
    private static func slackMessages(
        _ text: String, _ context: WidgetContext
    ) -> (rows: [WidgetModel.Row], channel: String?) {
        var rows: [WidgetModel.Row] = []
        var channels: Set<String> = []
        var author: String?
        var fields: [String: String] = [:]
        var body: [String] = []
        // After "Text:" only a separator ends the message. What people write may look like a field.
        var isText = false

        func finish() {
            defer { (author, fields, body, isText) = (nil, [:], [], false) }
            guard let author else { return }
            let said = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let time = fields["time"] ?? fields["date"] ?? fields["message_ts"]
            rows.append(.init(
                id: fields["message_ts"] ?? "", title: author, subtitle: said.isEmpty ? nil : slackText(said),
                trailing: time.map { slackTime($0, stamp: fields["message_ts"], context) },
                url: fields["permalink"].flatMap(slackLink)
            ))
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) where rows.count < WidgetContext.rowLimit {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || line == "---" || line.hasPrefix("=== ") {
                finish()
                continue
            }
            if isText {
                body.append(line)
                continue
            }
            // A message starts again at its author. The channel comes before the author, and belongs to the next.
            if let match = line.wholeMatch(of: /\*{0,2}(From|User|Author)(?::\*{0,2}|\*{2}:)\s*(.+)/.ignoresCase()) {
                if author != nil { finish() }
                author = slackName(String(match.2))
                continue
            }
            if body.isEmpty, let match = line.wholeMatch(
                of: /\*{0,2}(Channel|Time|Date|Message_ts|Message TS|Permalink|Participants|Reactions|Files|Thread|Text)(?::\*{0,2}|\*{2}:)\s*(.*)/
                    .ignoresCase()
            ) {
                let key = match.1.lowercased().replacingOccurrences(of: " ", with: "_")
                let value = String(match.2)
                if key == "channel" {
                    if author != nil { finish() }
                    channels.insert(slackName(value))
                } else if key == "text" {
                    isText = author != nil
                    if !value.isEmpty { body.append(value) }
                } else {
                    fields[key] = value
                }
                continue
            }
            if author != nil { body.append(line) }
        }
        finish()
        return (rows, channels.count == 1 ? channels.first : nil)
    }

    /// `Marina Alves <@U1> (ID: U1)` → `Marina Alves`.
    private static func slackName(_ text: String) -> String {
        let name = text.replacing(/<[@#][^>]*>|\(\s*(?:ID:)?\s*[A-Z0-9]{6,}\s*\)|\(<@[^)]*\)/, with: "")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? text : name
    }

    /// `<https://a.b|label>` → `label`, `<@U1|Theo>` → `@Theo`.
    private static func slackText(_ text: String) -> String {
        Markup.decoded(text.replacing(/<([@#!]?)([^<>|]+)(?:\|([^<>]*))?>/) { match in
            let mark = match.1 == "!" ? "@" : String(match.1)
            return mark + (match.3.map(String.init) ?? String(match.2))
        })
    }

    private static func slackTime(_ text: String, stamp: String?, _ context: WidgetContext) -> String {
        // The stamp is exact. The text has the time zone of whoever wrote it.
        context.when(stamp.map { .string($0) }) ?? context.when(.string(text)) ?? context.clipped(text, 24)
    }

    private static func slackLink(_ text: String) -> URL? {
        WebAddress.page(text.firstMatch(of: /https:\/\/[^\s)>|]+/).map { String($0.0) })
    }

    // MARK: Google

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

    private static func calendar(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let calendars = json.items("calendars") {
            return context.list(calendars.enumerated().map { index, item in
                var row = GenericMapper.row(item, index: index, context)
                row.symbol = "calendar"
                return row
            })
        }
        if let slots = json.items("timeSlots", "slots", "suggestions") {
            return context.list(slots.enumerated().compactMap { index, slot in
                guard let start = context.dates.read(slot.find("start", "startTime")) else { return nil }
                let end = context.dates.read(slot.find("end", "endTime"))
                let hours = [start, end].compactMap { $0 }.map { context.dates.time($0.date) }.joined(separator: " – ")
                var day = DateReader(timeZone: context.dates.timeZone).short(.init(date: start.date, hasTime: false), now: context.now)
                if hours.isEmpty { day = "" }
                return .init(id: "\(index)", title: hours, trailing: day, symbol: "clock")
            }, title: L("Horários livres", "Free times"))
        }
        let items = json.items("events", "items") ?? json.list ?? [json.find("event") ?? json]
        let events = items.prefix(WidgetContext.rowLimit).enumerated().compactMap { event($1, index: $0, calendar: json, context) }
        guard !events.isEmpty else { return nil }
        if events.count == 1, json.items("events", "items") == nil {
            return context.widget(.events(events), title: events[0].title, url: GenericMapper.page(json.find("event") ?? json))
        }
        return context.widget(.events(events.sorted { ($0.start, $0.id) < ($1.start, $1.id) }), title: L("Eventos", "Events"))
    }

    private static func event(
        _ item: JSONValue, index: Int, calendar: JSONValue, _ context: WidgetContext
    ) -> CalendarEvent? {
        guard let start = context.dates.read(item.find("start", "startTime", "start_time")) else { return nil }
        let end = context.dates.read(item.find("end", "endTime", "end_time"))?.date
        let isAllDay = !start.hasTime
        let entries = item.find("conferenceData")?.items("entryPoints") ?? []
        let join = [
            item.find("conferenceUrl", "hangoutLink", "joinUrl", "meetingUrl"),
            item.find("conferenceData")?.find("videoEntryPoint")?.find("uri"),
            entries.first { $0.text("entryPointType") == "video" }?.find("uri"), item.find("location"),
        ].lazy.compactMap { WebAddress.media($0) }.first
        let color = GenericMapper.color(item.text("colorHex", "backgroundColor"))
            ?? GenericMapper.color(item.find("label")?.text("backgroundColor"))
        var event = CalendarEvent(
            id: item.text("id", "eventId") ?? "event-\(index)", title: item.text("summary", "title", "name") ?? L("Sem título", "Untitled"),
            start: start.date, end: max(end ?? start.date.addingTimeInterval(isAllDay ? 86_400 : 3600), start.date),
            isAllDay: isAllDay, calendarName: item.text("calendarName") ?? "",
            attendees: (item.items("attendees", "participants") ?? []).prefix(20)
                .compactMap { $0.text("displayName", "name", "email") ?? $0.displayText },
            joinURL: join
        )
        if let color { event.colorHex = color }
        return event
    }

    private static func gmail(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let threads = json.items("threads", "drafts", "results") {
            return context.list(threads.compactMap { item in
                let messages = item.items("messages") ?? []
                let last = messages.last ?? item.find("message") ?? item
                let subject = item.text("subject") ?? messages.first?.text("subject") ?? last.text("subject")
                let snippet = last.text("snippet", "plaintextBody", "body") ?? item.text("snippet")
                guard subject != nil || snippet != nil else { return nil }
                return .init(
                    id: item.text("id", "threadId") ?? "", title: subject ?? L("(sem assunto)", "(no subject)"),
                    subtitle: joined(last.text("sender", "from").map(mailName), snippet.map { context.clipped(Markup.decoded($0), 160) }),
                    trailing: context.when(last.find("date", "internalDate", "receivedAt")), symbol: "envelope",
                    url: GenericMapper.page(item) ?? GenericMapper.page(last)
                )
            })
        }
        if let messages = json.items("messages") {
            let rows = messages.compactMap { item -> WidgetModel.Row? in
                guard let text = item.text("plaintextBody", "body", "snippet") else { return nil }
                return .init(
                    id: item.text("id") ?? "", title: item.text("sender", "from").map(mailName) ?? "",
                    subtitle: context.clipped(text, 400), trailing: context.when(item.find("date", "internalDate")),
                    url: GenericMapper.page(item)
                )
            }
            return context.thread(rows, title: messages.first?.text("subject"), url: GenericMapper.page(json))
        }
        let message = json.find("message", "draft") ?? json
        if let body = message.find("plaintextBody", "body", "snippet")?.stringValue, let subject = message.text("subject") {
            // Mail is plain text: a line that starts with # or - is not a heading or a list.
            return context.document(body, title: subject, url: GenericMapper.page(message))
        }
        return nil
    }

    /// `Marina Alves <marina@example.com>` → `Marina Alves`.
    private static func mailName(_ text: String) -> String {
        let name = text.prefix { $0 != "<" }.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        return name.isEmpty ? text.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) : name
    }

    private static func drive(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let files = json.items("files", "results", "items") {
            return context.list(files.filter { $0.objectValue != nil }.enumerated().map { index, item in
                var row = GenericMapper.row(item, index: index, context)
                row.subtitle = joined(item.text("ownerName", "owner", "owners"), item.text("contentSnippet", "snippet"))
                row.trailing = context.when(item.find("modifiedTime", "viewedByMeTime", "createdTime"))
                row.symbol = symbol(ofFile: item.text("mimeType"))
                row.imageURL = nil
                return row
            })
        }
        if let text = json.find("fileContent", "content", "text")?.stringValue {
            return context.document(text, title: json.text("title", "name"), url: GenericMapper.page(json))
        }
        return nil
    }

    private static func symbol(ofFile type: String?) -> String {
        guard let type = type?.lowercased() else { return "doc" }
        for (part, symbol) in [
            ("folder", "folder"), ("spreadsheet", "tablecells"), ("csv", "tablecells"), ("presentation", "rectangle.on.rectangle"),
            ("image/", "photo"), ("video/", "film"), ("audio/", "waveform"), ("pdf", "doc.richtext"), ("document", "doc.text"),
            ("text/", "doc.text"),
        ] where type.contains(part) {
            return symbol
        }
        return "doc"
    }

    // MARK: GitHub

    private static func github(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let items = json.items("items", "issues", "pull_requests", "nodes") ?? json.list {
            let known = items.filter { $0.find("number") != nil && $0.text("title") != nil }
            guard !known.isEmpty else { return nil }
            return context.list(known.map { item in
                .init(
                    id: item.text("html_url", "url", "id") ?? "", title: item.text("title") ?? "",
                    subtitle: joined(repository(of: item), item.text("number").map { "#\($0)" }, item.text("user", "author")),
                    trailing: context.when(item.find("updated_at", "created_at")), symbol: symbol(ofGitHub: item),
                    url: githubPage(item)
                )
            })
        }
        let item = json.find("issue", "pull_request") ?? json
        guard let number = item.text("number"), let title = item.text("title") else { return nil }
        return context.fields(
            [
                context.field(L("Repositório", "Repository"), repository(of: item)),
                context.field(L("Estado", "Status"), githubState(item)),
                context.field(L("Autor", "Author"), item.text("user", "author")),
                context.field(L("Responsável", "Assignee"), item.text("assignees", "assignee")),
                context.field(L("Etiquetas", "Labels"), item.text("labels")),
                context.field(L("Atualizado", "Updated"), context.when(item.find("updated_at", "created_at"))),
                context.field(L("Descrição", "Description"), item.text("body")),
            ],
            title: "#\(number) · \(title)", url: githubPage(item)
        )
    }

    private static func githubPage(_ item: JSONValue) -> URL? {
        // "url" is the address of the API, which is no page.
        WebAddress.page(item.find("html_url")) ?? GenericMapper.page(item).flatMap { $0.host == "api.github.com" ? nil : $0 }
    }

    private static func repository(of item: JSONValue) -> String? {
        if let name = item.find("repository")?.text("full_name", "nameWithOwner", "name") { return name }
        let address = item.text("repository_url") ?? githubPage(item)?.absoluteString
        guard let match = address?.firstMatch(of: /github\.com\/(?:repos\/)?([^\/\s]+\/[^\/\s]+)/) else { return nil }
        return String(match.1)
    }

    private static func githubState(_ item: JSONValue) -> String? {
        if item.find("merged")?.boolValue == true || item.find("merged_at") != nil { return L("Mesclado", "Merged") }
        if item.find("draft")?.boolValue == true { return L("Rascunho", "Draft") }
        return switch item.text("state")?.lowercased() {
        case "open": L("Aberto", "Open")
        case "closed": L("Fechado", "Closed")
        default: item.text("state")
        }
    }

    private static func symbol(ofGitHub item: JSONValue) -> String {
        if item.find("pull_request", "head", "merged_at") != nil { return "arrow.triangle.pull" }
        return item.text("state")?.lowercased() == "closed" ? "checkmark.circle" : "smallcircle.filled.circle"
    }

    // MARK: Higgsfield

    private static func higgsfield(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        let media = MediaFinder.all(in: json)
        guard !media.isEmpty else { return nil }
        let title = context.call.arguments.text("prompt") ?? context.call.arguments.find("params")?.text("prompt")
        return context.widget(.media(media), title: title.map { context.clipped($0, 80) })
    }

    private static func joined(_ parts: String?...) -> String? {
        let parts = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
