import Foundation
import NocthlyCore

/// Turns what a server's tool answered into something to look at.
///
/// In order: the tool's own MCP App, the mapper of a known service, then a generic reading of the data. Results
/// come from outside and change shape, so everything here is a guess that falls through to the next when it fails.
public enum WidgetMapper {
    /// `nil` when the result is an error, is empty, or only confirms that something was done.
    /// - Parameters:
    ///   - tools: those of the connection that the person may use now. Without them, the widget has no actions.
    ///   - showsApps: `false` draws a tool that has its own view natively too.
    public static func widget(
        call: ToolCall, tool: ToolDescriptor, result: ToolResult, connection: ConnectionConfig, tools: [ToolDescriptor] = [],
        showsApps: Bool = true, now: Date = .now, timeZone: TimeZone = .current
    ) -> WidgetModel? {
        guard !result.isError else { return nil }
        var toolName = tool.name
        if case .connection(_, let name) = tool.origin { toolName = name }
        let context = WidgetContext(
            call: call, toolName: toolName, toolTitle: tool.title, connection: connection,
            tools: Dictionary(tools.compactMap { tool in
                if case .connection(connection.id, let name) = tool.origin { (name, tool) } else { nil }
            }, uniquingKeysWith: { first, _ in first }), now: now, dates: DateReader(timeZone: timeZone)
        )
        if showsApps, let uri = tool.appResourceURI, uri.hasPrefix("ui://") {
            return context.widget(
                .app(connectionID: connection.id, resourceURI: uri, input: call.arguments, result: result)
            )
        }
        let payload = Payload(result)
        guard !ServiceMappers.foundNothing(payload, context) else { return nil }
        return ServiceMappers.widget(payload, context) ?? GenericMapper.widget(payload, context)
    }
}

struct WidgetContext {
    static let rowLimit = 50
    static let documentLimit = 20_000

    var call: ToolCall
    /// The name on the server.
    var toolName: String
    var toolTitle: String
    var connection: ConnectionConfig
    /// What can be used of the connection now, by the server's names.
    var tools: [String: ToolDescriptor] = [:]
    var now: Date
    var dates: DateReader

    /// What was searched for.
    var query: String? {
        call.arguments.text("query", "q", "search", "keywords", "keyword").flatMap { $0.count <= 80 ? $0 : nil }
    }

    /// What was searched for, or what the tool is called.
    var title: String { query.map { L("Busca: \($0)", "Search: \($0)") } ?? toolTitle }

    /// What to say beside the name of the service about things that speak for themselves: where they all are, else
    /// what was searched for, else nothing. The name of a tool helps nobody there.
    func place(_ common: String?) -> String? { common.map { clipped($0, 80) } ?? (query == nil ? "" : nil) }

    func widget(_ content: WidgetModel.Content, title: String? = nil, url: URL? = nil, place: String? = nil) -> WidgetModel {
        let name = ConnectionCatalog.entry(id: connection.catalogID)?.name ?? connection.name
        return WidgetModel(
            title: clipped(title ?? self.title, 160), serviceName: name, serviceID: connection.catalogID, connectionID: connection.id,
            content: content, openURL: url, place: place
        )
    }

    func document(_ markdown: String, title: String? = nil, url: URL? = nil) -> WidgetModel? {
        let markdown = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !markdown.isEmpty else { return nil }
        return widget(.document(markdown: clipped(markdown, Self.documentLimit)), title: title, url: url)
    }

    /// One thing with its text, which may be empty.
    func page(_ about: WidgetModel.Row, _ markdown: String, title: String? = nil, url: URL? = nil, place: String? = nil) -> WidgetModel {
        let markdown = clipped(markdown.trimmingCharacters(in: .whitespacesAndNewlines), Self.documentLimit)
        var made = widget(.document(markdown: markdown), title: title ?? about.title, url: url ?? about.url, place: place)
        made.about = about
        made.about?.title = clipped(about.title, 200)
        return made
    }

    func list(_ rows: [WidgetModel.Row], title: String? = nil, url: URL? = nil, place: String? = nil) -> WidgetModel? {
        guard !rows.isEmpty else { return nil }
        return widget(.list(unique(rows)), title: title, url: url, place: place)
    }

    func thread(_ rows: [WidgetModel.Row], title: String? = nil, url: URL? = nil, place: String? = nil) -> WidgetModel? {
        guard !rows.isEmpty else { return nil }
        return widget(.thread(unique(rows)), title: title, url: url, place: place)
    }

    func fields(_ fields: [WidgetModel.Field?], title: String? = nil, url: URL? = nil) -> WidgetModel? {
        let fields = fields.compactMap { $0 }
        guard !fields.isEmpty else { return nil }
        return widget(.fields(Array(fields.prefix(20))), title: title, url: url)
    }

    func field(_ label: String, _ value: String?) -> WidgetModel.Field? {
        value.map { WidgetModel.Field(label: label, value: clipped($0, 300)) }
    }

    /// The date in `value` for the end of a row.
    func when(_ value: JSONValue?) -> String? { dates.read(value).map { dates.short($0, now: now) } }

    func date(_ value: JSONValue?) -> Date? { dates.read(value)?.date }

    /// SwiftUI needs different ids, and servers repeat them or leave them out.
    private func unique(_ rows: [WidgetModel.Row]) -> [WidgetModel.Row] {
        var seen: Set<String> = []
        var pictures = 0
        return rows.prefix(Self.rowLimit).enumerated().map { index, row in
            var row = row
            if row.id.isEmpty || !seen.insert(row.id).inserted {
                row.id += "#\(index)"
                seen.insert(row.id)
            }
            row.title = clipped(row.title, 200)
            row.subtitle = row.subtitle.map { clipped($0, 400) }
            if let url = row.imageURL, InlinePictures.isAddress(url) {
                // A widget is saved with its conversation.
                pictures += url.absoluteString.utf8.count
                if pictures > InlinePictures.byteLimit { row.imageURL = nil }
            }
            return row
        }
    }

    func clipped(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : text.prefix(limit).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

/// A result, whichever way the server packed it.
struct Payload {
    /// The data, from the structured part or from JSON in the text.
    var json: JSONValue?
    /// The text, when it is not just the data again.
    var text: String
    var images: [ImageAttachment]
    var links: [(url: String, title: String?)]

    init(_ result: ToolResult) {
        var texts: [String] = []
        images = []
        links = []
        for part in result.content {
            switch part {
            case .text(let text): texts.append(text)
            case .image(let image): images.append(image)
            case .link(let url, let title): links.append((url, title))
            }
        }
        text = texts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)

        if let structured = result.structured, !structured.isBlank {
            json = Self.unwrapped(structured)
        } else if let whole = Self.parsed(text) {
            json = Self.unwrapped(whole)
        } else if texts.count > 1 {
            // One block for each item.
            let items = texts.compactMap(Self.parsed)
            if items.count == texts.count { json = .array(items.map(Self.unwrapped)) }
        }
        if case .string(let inner)? = json {
            text = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            json = nil
        } else if json != nil, Self.looksLikeJSON(text) {
            text = ""
        }
    }

    private static func looksLikeJSON(_ text: String) -> Bool { text.hasPrefix("{") || text.hasPrefix("[") }

    static func parsed(_ text: String) -> JSONValue? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), text.hasSuffix("```"), let line = text.firstIndex(where: \.isNewline) {
            text = String(text[line...].dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard looksLikeJSON(text) else { return nil }
        return try? JSONValue(parsing: text)
    }

    /// Takes off envelopes such as `{"result": …}` and `{"success": true, "data": …}`, and JSON inside a string.
    static func unwrapped(_ value: JSONValue) -> JSONValue {
        var value = value
        for _ in 0..<5 {
            if case .string(let text) = value {
                guard let inner = parsed(text) else { return value }
                value = inner
                continue
            }
            guard let object = value.objectValue else { return value }
            let kept = object.filter { key, value in
                !value.isNull && !["success", "ok", "error", "jsonrpc"].contains(JSONValue.normalized(key))
            }
            guard kept.count == 1, let (key, inner) = kept.first,
                ["result", "data", "response", "output", "content", "payload", "structuredcontent"]
                    .contains(JSONValue.normalized(key))
            else { return value }
            value = inner
        }
        return value
    }
}
