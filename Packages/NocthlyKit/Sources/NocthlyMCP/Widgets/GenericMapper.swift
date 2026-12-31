import Foundation
import NocthlyCore

/// Reads data from services it knows nothing about, by what it is made of. A start and an end make an event, a state
/// and somebody responsible an issue, a subject and a sender mail, an author and a text a message, a number for each
/// day a chart. Other objects with titles become a list, the rest a table, one object its fields, media a gallery, and
/// text a document.
enum GenericMapper {
    static let titleKeys = [
        "title", "name", "summary", "subject", "displayName", "fullName", "headline", "label", "question",
        "filename", "path", "file",
    ]
    static let subtitleKeys = [
        "subtitle", "snippet", "highlight", "excerpt", "description", "contentSnippet", "status", "state", "type",
        "kind", "email", "text",
    ]
    static let dateKeys = [
        "updatedAt", "modifiedTime", "lastModified", "lastEditedTime", "modifiedAt", "timestamp", "date", "datetime",
        "start", "dueDate", "publishedAt", "createdAt", "createdTime", "created", "updated", "time",
    ]
    static let urlKeys = [
        "url", "htmlUrl", "webUrl", "viewUrl", "htmlLink", "webViewLink", "permalink", "link", "href",
    ]
    private static let listKeys = [
        "results", "items", "data", "records", "entries", "issues", "files", "messages", "threads", "events", "pages",
        "meetings", "documents", "notes", "tasks", "projects", "users", "matches", "rows", "values", "list", "result",
    ]
    private static let textKeys = [
        "markdown", "content", "text", "body", "plaintextBody", "fileContent", "transcript", "summary", "description",
        "answer", "output", "message",
    ]
    /// All that a mere "done" says.
    private static let confirmationKeys: Set<String> = [
        "ok", "success", "status", "message", "id", "ids", "result", "done", "deleted", "updated", "created", "count",
        "ts", "uuid", "requestid", "affected", "code", "acknowledged", "modified",
    ]

    static func widget(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json, let widget = widget(json, context) { return widget }
        let inline = MediaFinder.inline(payload.images)
        if !inline.isEmpty { return context.widget(.media(inline)) }
        if let widget = text(payload.text, context) { return widget }
        let rows = payload.links.enumerated().compactMap { index, link -> WidgetModel.Row? in
            guard let url = WebAddress.page(link.url) else { return nil }
            return .init(id: "\(index)", title: link.title ?? url.host ?? link.url, subtitle: url.host, symbol: "link", url: url)
        }
        return context.list(rows)
    }

    // MARK: Data

    static func widget(_ json: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        switch json {
        case .array(let values): return collection(values, context)
        case .object: return object(json, context)
        case .string(let text): return self.text(text, context)
        case .null, .bool, .int, .double: return nil
        }
    }

    private static func collection(_ values: [JSONValue], _ context: WidgetContext, title: String? = nil) -> WidgetModel? {
        let values = (JSONValue.array(values).list ?? []).filter { !$0.isBlank }
        guard !values.isEmpty else { return nil }
        let objects = values.filter { $0.objectValue != nil }
        guard objects.count * 2 >= values.count else {
            let media = MediaFinder.all(in: .array(values))
            if media.count * 2 >= values.count { return context.widget(.media(media), title: title) }
            let rows = values.enumerated().compactMap { index, value in
                value.displayText.map {
                    WidgetModel.Row(id: "\(index)", title: $0, url: WebAddress.page(value))
                }
            }
            return context.list(rows, title: title)
        }
        let media = objects.compactMap { MediaFinder.own($0) }
        // A picture beside each item belongs in the item's row. A gallery is for items that are the picture.
        let isGallery = objects.count { $0.find(Array(titleKeys.prefix(3))) == nil || isMedia($0) } * 2 >= objects.count
        if isGallery, media.count * 2 >= objects.count {
            return context.widget(.media(MediaFinder.bounded(media)), title: title)
        }
        if let known = CalendarMapper.list(objects, context) ?? MailMapper.list(objects, context) ?? IssueMapper.list(objects, context)
            ?? ChatMapper.list(objects, context) ?? NumberMapper.series(objects, context, title: title) {
            return known
        }
        if objects.allSatisfy(DocumentMapper.isFile) {
            return context.list(objects.enumerated().map { DocumentMapper.file($1, index: $0, context) }, title: title, place: context.place(nil))
        }
        // Several numbers about each thing are there to be compared.
        if measures(objects) >= 2, let table = table(objects, context, title: title) { return table }
        let titled = objects.count { $0.find(titleKeys) != nil }
        if titled * 2 >= objects.count {
            return context.list(objects.enumerated().map { row($1, index: $0, context) }, title: title)
        }
        return table(objects, context, title: title) ?? object(objects[0], context)
    }

    /// How many of the values that all of them have are numbers.
    private static func measures(_ objects: [JSONValue]) -> Int {
        (objects.first?.objectValue ?? [:]).count { key, _ in
            !isIdentifier(key) && !["number", "priority", "position", "order", "index"].contains(JSONValue.normalized(key))
                && objects.allSatisfy { object in
                    switch object.objectValue?[key] {
                    // Dates come as numbers too.
                    case .int(let value)?: abs(value) < 1_000_000_000
                    case .double?: true
                    default: false
                    }
                }
        }
    }

    private static func isMedia(_ object: JSONValue) -> Bool {
        MediaFinder.kind(named: object.text("mimeType", "contentType", "mediaType", "type", "kind")) != nil
            || WebAddress.media(object.find("url", "src", "uri")).flatMap(MediaFinder.kind(of:)) != nil
    }

    static func row(_ item: JSONValue, index: Int, _ context: WidgetContext) -> WidgetModel.Row {
        let title = item.find(titleKeys)?.displayText
        let subtitle = subtitleKeys.lazy.compactMap { item.text($0) }.first { $0 != title }
        let image = WebAddress.media(item.find("thumbnailUrl", "thumbnail", "imageUrl", "image", "avatarUrl", "avatar", "picture"))
        return .init(
            id: item.text("id", "uuid", "key", "identifier") ?? "", title: title ?? L("Item \(index + 1)", "Item \(index + 1)"),
            subtitle: subtitle, trailing: dateKeys.lazy.compactMap { context.when(item.find($0)) }.first,
            imageURL: image, colorHex: color(item.text("colorHex", "color", "backgroundColor")),
            url: page(item)
        )
    }

    static func page(_ item: JSONValue) -> URL? { urlKeys.lazy.compactMap { WebAddress.page(item.find($0)) }.first }

    static func color(_ text: String?) -> String? {
        guard let text, text.wholeMatch(of: /#[0-9a-fA-F]{6}/) != nil else { return nil }
        return text.uppercased()
    }

    static func table(_ objects: [JSONValue], _ context: WidgetContext, title: String? = nil) -> WidgetModel? {
        let sample = objects.prefix(WidgetContext.rowLimit)
        var uses: [String: Int] = [:]
        for object in sample {
            for (key, value) in object.objectValue ?? [:] where value.displayText != nil && WebAddress.page(value) == nil {
                uses[key, default: 0] += 1
            }
        }
        let common = uses.filter { $0.value * 2 >= sample.count }.map(\.key)
        let useful = common.filter { !isIdentifier($0) }
        let columns = (useful.isEmpty ? common : useful).sorted(by: isBefore).prefix(6)
        guard !columns.isEmpty else { return nil }
        let rows = sample.map { object in
            columns.map { key in cell(object[key], key: key, context) ?? "" }
        }
        return context.widget(.table(columns: columns.map(label), rows: rows), title: title)
    }

    private static func object(_ object: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let members = object.objectValue, !object.isBlank else { return nil }
        let title = titleKeys.prefix(4).lazy.compactMap { object.text($0) }.first

        if let free = CalendarMapper.free(object, context) { return free }
        if let list = mainList(members) { return collection(list, context) }
        // A known list with nothing in it means that nothing was found, whatever stands around it.
        if hasEmptyList(members), title == nil { return nil }

        if let known = CalendarMapper.list([object], context) ?? (MailMapper.isMail(object) ? MailMapper.page(object, context) : nil)
            ?? IssueMapper.page(object, context) ?? NumberMapper.single(object, context) {
            return known
        }
        let url = page(object)
        // One with little else in it, such as a chart and its title, is there to be seen.
        let isPicture = members.count <= 4 && members.values.contains { InlinePictures.isStart(of: $0.stringValue ?? "") }
        if isMedia(object) || isPicture || title == nil {
            let media = MediaFinder.all(in: object)
            if !media.isEmpty { return context.widget(.media(media), title: title, url: nil) }
        }
        for key in textKeys {
            guard let text = object.find(key)?.stringValue, text.count > 280 || text.contains(where: \.isNewline) else { continue }
            return context.document(Markup.plainMarkdown(text), title: title, url: url)
        }
        if members.allSatisfy({ $0.value.isBlank || confirmationKeys.contains(JSONValue.normalized($0.key)) }) { return nil }
        // One envelope around one object: {"issue": {...}}.
        let inner = members.filter { !$0.value.isBlank }
        if inner.count == 1, let value = inner.first?.value, value.objectValue != nil { return widget(value, context) }

        let visible = members.filter { key, value in
            value.displayText != nil && !isIdentifier(key) && WebAddress.page(value) == nil
                && object.text(key) != title
        }
        let fields = visible.keys.sorted(by: isBefore).map { key in
            context.field(label(key), cell(members[key], key: key, context))
        }
        return context.fields(fields, title: title, url: url)
    }

    private static func mainList(_ members: [String: JSONValue]) -> [JSONValue]? {
        let lists = members.compactMapValues { value -> [JSONValue]? in
            guard let list = value.arrayValue, list.contains(where: { $0.objectValue != nil }) else { return nil }
            return list
        }
        for key in listKeys {
            if let list = lists.first(where: { JSONValue.normalized($0.key) == key })?.value { return list }
        }
        // Without a telling name, a list is the point of the object only when there is little else.
        guard lists.count == 1, members.count(where: { !$0.value.isBlank }) <= 3 else { return nil }
        return lists.first?.value
    }

    private static func hasEmptyList(_ members: [String: JSONValue]) -> Bool {
        members.contains { $0.value.arrayValue?.isEmpty == true && listKeys.contains(JSONValue.normalized($0.key)) }
    }

    private static func cell(_ value: JSONValue?, key: String, _ context: WidgetContext) -> String? {
        let name = JSONValue.normalized(key)
        let isDate = value?.stringValue != nil || name.hasSuffix("at") || name.contains("date") || name.contains("time")
        if isDate, let when = context.when(value) { return when }
        return value?.displayText.map { context.clipped($0, 200) }
    }

    static func isIdentifier(_ key: String) -> Bool {
        let name = JSONValue.normalized(key)
        return ["id", "uuid", "etag", "object", "cursor", "nextcursor", "nextpagetoken", "hash", "sha"].contains(name)
            || key.hasSuffix("_id") || key.hasSuffix("Id") || key.hasSuffix("ID") || name.hasSuffix("uuid")
    }

    /// JSON objects have no order here, so give people the telling keys first.
    private static func isBefore(_ first: String, _ second: String) -> Bool {
        let order = [
            "key", "identifier", "number", "name", "title", "status", "state", "type", "priority", "assignee", "owner",
            "author", "date", "start", "end", "duedate",
        ]
        let (a, b) = (JSONValue.normalized(first), JSONValue.normalized(second))
        return (order.firstIndex(of: a) ?? order.count, a, first) < (order.firstIndex(of: b) ?? order.count, b, second)
    }

    static func label(_ key: String) -> String {
        switch JSONValue.normalized(key) {
        case "name": L("Nome", "Name")
        case "title": L("Título", "Title")
        case "status", "state": L("Estado", "Status")
        case "type", "kind": L("Tipo", "Type")
        case "priority": L("Prioridade", "Priority")
        case "assignee", "assignees": L("Responsável", "Assignee")
        case "owner", "ownername": L("Dono", "Owner")
        case "author": L("Autor", "Author")
        case "date": L("Data", "Date")
        case "duedate": L("Prazo", "Due date")
        case "start", "startdate": L("Início", "Start")
        case "end", "enddate": L("Fim", "End")
        case "createdat", "created", "createdtime": L("Criado", "Created")
        case "updatedat", "updated", "modifiedtime": L("Atualizado", "Updated")
        case "description": L("Descrição", "Description")
        case "labels", "tags": L("Etiquetas", "Labels")
        case "project": L("Projeto", "Project")
        case "team": L("Time", "Team")
        case "email": L("E-mail", "Email")
        case "location": L("Local", "Location")
        case "size", "filesize": L("Tamanho", "Size")
        case "total", "totalcount", "count": L("Total", "Total")
        default: readable(key)
        }
    }

    /// `lastSeenAt` and `last_seen_at` → `Last seen at`.
    private static func readable(_ key: String) -> String {
        let spaced = key.replacing(/([a-z0-9])([A-Z])/) { "\($0.1) \($0.2)" }
        return ServerTool.readable(spaced.lowercased())
    }

    // MARK: Text

    static func text(_ text: String, _ context: WidgetContext) -> WidgetModel? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace)
        let urls = words.map { WebAddress.page(String($0)) }
        if words.count <= MediaFinder.limit, urls.allSatisfy({ $0 != nil }) {
            let media = MediaFinder.all(in: .array(words.map { .string(String($0)) }))
            if media.count == words.count { return context.widget(.media(media)) }
        }
        // "Page created." and the like: the assistant's own words say it better.
        guard text.count > 200 || text.contains(where: \.isNewline) else { return nil }
        return context.document(Markup.plainMarkdown(text))
    }
}
