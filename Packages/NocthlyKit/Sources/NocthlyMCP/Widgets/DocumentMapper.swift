import Foundation
import NocthlyCore

/// Pages, notes and files.
enum DocumentMapper {
    typealias Page = WidgetModel.Page

    // MARK: Notion

    static func notion(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json {
            if let results = json.items("results", "pages") ?? json.list {
                let items = results.filter { $0.objectValue != nil }
                // The rows of a database are whatever the database is about.
                if !items.isEmpty, items.allSatisfy({ !$0.has("type", "object", "highlight", "title") }) {
                    return IssueMapper.list(items, context) ?? NumberMapper.series(items, context) ?? GenericMapper.table(items, context)
                }
                return context.list(items.enumerated().map { notionRow($1, index: $0, context) }, place: context.place(nil))
            }
            guard let text = json.find("text", "content", "markdown")?.stringValue else { return nil }
            return notionPage(text, title: json.text("title", "name"), url: GenericMapper.page(json), icon: json.find("icon"), context)
        }
        guard payload.text.contains("<page") || payload.text.contains("<content>") else { return nil }
        let page = Markup.elements("page", in: payload.text).first?.attributes ?? [:]
        return notionPage(
            payload.text, title: page["title"], url: WebAddress.page(page["url"]), icon: page["icon"].map { .string($0) }, context
        )
    }

    private static func notionRow(_ item: JSONValue, index: Int, _ context: WidgetContext) -> WidgetModel.Row {
        var row = GenericMapper.row(item, index: index, context)
        let kind = item.text("type", "object")
        let time = item.find("timestamp", "last_edited_time", "updated_at", "created_time")
        let title = item.text("title", "name").map(leadingEmoji) ?? (emoji: nil, rest: L("Sem título", "Untitled"))
        row.title = title.rest
        row.subtitle = (item.text("highlight", "snippet", "text") ?? kind).map(plain)
        row.trailing = context.when(time)
        row.date = context.date(time)
        row.symbol = symbol(ofNotion: kind)
        // What Notion finds in other services is not a page.
        if row.symbol == "doc.text" || row.symbol == "tablecells" {
            let place = item.text("path", "breadcrumb") ?? item.names("ancestors", "parents").joined(separator: " › ").nonEmpty ?? item.find("parent")?.text("title", "name")
            row.detail = .page(.init(kind: row.symbol == "tablecells" ? .database : .page, emoji: emoji(item.find("icon")) ?? title.emoji, place: place))
            if kind == "page" { context.mark(&row, as: Things.page(item["id"]?.stringValue, context)) }
        }
        return row
    }

    private static func notionPage(_ text: String, title: String?, url: URL?, icon: JSONValue?, _ context: WidgetContext) -> WidgetModel? {
        let markdown = notionText(text)
        let element = Markup.elements("page", in: String(text.prefix(4000))).first?.attributes ?? [:]
        guard let name = title ?? element["title"] else { return context.document(markdown, url: url) }
        let split = leadingEmoji(name)
        let path = text.range(of: "<ancestor-path>").flatMap { start in
            text[start.upperBound...].range(of: "</ancestor-path>").map { String(text[start.upperBound..<$0.lowerBound].prefix(4000)) }
        }
        // The nearest comes first.
        let parents = path.map { $0.matches(of: /\btitle="([^"]{1,80})"/).map { Markup.decoded(String($0.1)) }.reversed().joined(separator: " › ") }
        guard !markdown.isEmpty || url != nil else { return nil }
        var about = WidgetModel.Row(id: url?.absoluteString ?? name, title: split.rest, url: url, detail: .page(.init(
            emoji: emoji(icon) ?? emoji(element["icon"].map { .string($0) }) ?? split.emoji, place: parents?.nonEmpty
        )))
        context.mark(&about, as: Things.page(url?.absoluteString, context))
        return context.page(about, markdown, title: name, place: "")
    }

    /// The page itself, without the envelope that describes where it lives.
    private static func notionText(_ text: String) -> String {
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

    // MARK: Drive

    static func drive(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let files = json.items("files", "results", "items") {
            return context.list(files.filter { $0.objectValue != nil }.enumerated().map { file($1, index: $0, context) }, place: context.place(nil))
        }
        guard let text = json.find("fileContent", "content", "text")?.stringValue else { return nil }
        guard let title = json.text("title", "name") else { return context.document(text, url: GenericMapper.page(json)) }
        guard !text.allSatisfy(\.isWhitespace) else { return nil }
        let about = WidgetModel.Row(id: title, title: title, url: GenericMapper.page(json), detail: .page(.init(kind: kind(of: json, title: title))))
        return context.page(about, text, place: "")
    }

    /// A file of any service.
    static func file(_ item: JSONValue, index: Int, _ context: WidgetContext) -> WidgetModel.Row {
        var row = GenericMapper.row(item, index: index, context)
        let time = item.find("modifiedTime", "lastModifiedDateTime", "updatedAt", "viewedByMeTime", "createdTime")
        let kind = kind(of: item, title: row.title)
        row.subtitle = [item.text("ownerName", "owner", "owners"), item.text("contentSnippet", "snippet")].compactMap { $0 }
            .joined(separator: " · ").nonEmpty
        row.trailing = context.when(time)
        row.date = context.date(time)
        row.symbol = symbol(of: kind)
        row.imageURL = nil
        row.detail = .page(.init(kind: kind, place: item.text("folderName", "parentName", "folder")))
        return row
    }

    static func isFile(_ item: JSONValue) -> Bool {
        item.find("mimeType") != nil && item.text("name", "title", "filename") != nil && MediaFinder.own(item) == nil
    }

    private static func kind(of item: JSONValue, title: String) -> Page.Kind {
        let type = item.text("mimeType", "fileType")?.lowercased() ?? ""
        for (part, kind) in [
            ("folder", Page.Kind.folder), ("spreadsheet", .sheet), ("csv", .sheet), ("excel", .sheet), ("presentation", .slides),
            ("powerpoint", .slides), ("image/", .image), ("video/", .video), ("audio/", .audio), ("pdf", .pdf), ("document", .text),
            ("msword", .text), ("zip", .archive), ("json", .code), ("javascript", .code), ("text/x-", .code), ("text/", .page),
        ] where type.contains(part) {
            return kind
        }
        return .init(fileName: title)
    }

    private static func symbol(of kind: Page.Kind) -> String {
        switch kind {
        case .folder: "folder"
        case .database, .sheet: "tablecells"
        case .slides: "rectangle.on.rectangle"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "doc.richtext"
        case .page, .text: "doc.text"
        case .archive, .code, .other: "doc"
        }
    }

    // MARK: Obsidian

    /// Vaults answer with paths, or with the text of the note that was asked for.
    static func obsidian(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        let asked = context.call.arguments.text("path", "filepath", "filename", "file", "note")
        guard let json = payload.json else {
            guard let asked, asked.lowercased().hasSuffix(".md"), !payload.text.isEmpty, !payload.text.hasPrefix("Error") else { return nil }
            return note(asked, payload.text, context)
        }
        if let items = json.items("files", "results", "notes", "matches") ?? json.list {
            let rows = items.enumerated().compactMap { index, item -> WidgetModel.Row? in
                guard let path = item.stringValue ?? item.text("path", "filename", "file", "name") else { return nil }
                let split = split(path)
                let context = item.items("matches", "context")?.first
                let said = (context?.text("context", "text", "snippet") ?? item.text("snippet", "excerpt", "context")).map(plain)
                return .init(
                    id: path, title: split.title, subtitle: said ?? split.place, symbol: path.hasSuffix("/") ? "folder" : "doc.text", url: GenericMapper.page(item),
                    detail: .page(.init(kind: path.hasSuffix("/") ? .folder : .page, emoji: split.emoji, place: split.place))
                )
            }
            return rows.count * 2 >= items.count ? context.list(rows, place: context.place(nil)) : nil
        }
        guard let text = json.find("content", "markdown", "text")?.stringValue, let path = json.text("path", "filename") ?? asked else { return nil }
        return note(path, text, context)
    }

    private static func note(_ path: String, _ text: String, _ context: WidgetContext) -> WidgetModel {
        let split = split(path)
        // Properties stand between two lines of dashes at the top.
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("---\n"), let end = text.dropFirst(4).range(of: "\n---") { text = String(text[end.upperBound...]) }
        let about = WidgetModel.Row(id: path, title: split.title, detail: .page(.init(emoji: split.emoji, place: split.place)))
        return context.page(about, text, place: "")
    }

    /// `Projetos/Nocthly/🚀 Lançamento.md`
    private static func split(_ path: String) -> (title: String, emoji: String?, place: String?) {
        var parts = path.split(separator: "/").map(String.init)
        var name = parts.popLast() ?? path
        if name.lowercased().hasSuffix(".md") { name = String(name.dropLast(3)) }
        let title = leadingEmoji(name)
        return (title.rest, title.emoji, parts.joined(separator: " › ").nonEmpty)
    }

    // MARK: Emoji

    private static func emoji(_ icon: JSONValue?) -> String? {
        guard let text = icon?.stringValue ?? icon?.find("emoji")?.stringValue, text.count == 1, let first = text.first, isEmoji(first) else { return nil }
        return text
    }

    /// People often begin a title with a picture, which is then as good as an icon.
    static func leadingEmoji(_ title: String) -> (emoji: String?, rest: String) {
        guard let first = title.first, isEmoji(first) else { return (nil, title) }
        let rest = title.dropFirst().trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (nil, title) : (String(first), rest)
    }

    private static func isEmoji(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first, !first.isASCII else { return false }
        return first.properties.isEmojiPresentation || (first.properties.isEmoji && character.unicodeScalars.contains("\u{FE0F}"))
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
