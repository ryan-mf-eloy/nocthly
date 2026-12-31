import Foundation
import NocthlyCore

/// Reading JSON whose exact shape is not promised: services rename and nest things without notice.
extension JSONValue {
    /// The first of `keys` that holds something. `created_at`, `createdAt` and `Created at` are the same key.
    func find(_ keys: String...) -> JSONValue? { find(keys) }

    func find(_ keys: [String]) -> JSONValue? {
        guard let object = objectValue else { return nil }
        var normalized: [String: JSONValue] = [:]
        // Sorted, so that two spellings of one key always give the same answer.
        for (key, value) in object.sorted(by: { $0.key < $1.key }) where !value.isBlank {
            let name = Self.normalized(key)
            if normalized[name] == nil { normalized[name] = value }
        }
        return keys.lazy.compactMap { normalized[Self.normalized($0)] }.first
    }

    func text(_ keys: String...) -> String? { find(keys)?.displayText }

    func items(_ keys: String...) -> [JSONValue]? {
        guard let object = objectValue else { return nil }
        let wanted = keys.map(Self.normalized)
        return wanted.lazy.compactMap { name in
            object.first { Self.normalized($0.key) == name }?.value.list
        }.first
    }

    /// Whether one of `keys` is there, even with nothing in it: an issue without anybody still has a place for them.
    func has(_ keys: String...) -> Bool {
        guard let object = objectValue else { return false }
        let wanted = Set(keys.map(Self.normalized))
        return object.keys.contains { wanted.contains(Self.normalized($0)) }
    }

    /// Names of people or labels, whether they come as text, as objects, or inside a page of a list.
    func names(_ keys: String..., limit: Int = 8) -> [String] {
        guard let value = find(keys) else { return [] }
        let values = value.list ?? value.items("nodes", "items", "edges", "data", "values") ?? [value]
        let names = values.compactMap { item -> String? in
            guard let name = (item.find("node") ?? item).displayText else { return nil }
            return name.count > 60 ? String(name.prefix(60)) + "…" : name
        }
        return Array(names.prefix(limit))
    }

    /// The items of an array, as far as a widget could ever show them.
    var list: [JSONValue]? { arrayValue.map { $0.count > 200 ? Array($0.prefix(200)) : $0 } }

    static func normalized(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Nothing a person would read.
    var isBlank: Bool {
        switch self {
        case .null: true
        case .string(let text): text.allSatisfy(\.isWhitespace)
        case .array(let values): values.allSatisfy(\.isBlank)
        case .object(let object): object.values.allSatisfy(\.isBlank)
        case .bool, .int, .double: false
        }
    }

    /// One line for a value: people and tags by name, lists by their first items.
    var displayText: String? {
        switch self {
        case .null: return nil
        case .bool(let value): return value ? L("Sim", "Yes") : L("Não", "No")
        case .int(let value): return String(value)
        case .double(let value):
            return value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(AppLanguage.current.locale))
        case .string(let text):
            guard !InlinePictures.isStart(of: text) else { return nil }
            // Shown on a line or two, whatever the length of what came.
            let line = text.prefix(2000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.isEmpty ? nil : line
        case .array(let values):
            let texts = values.lazy.compactMap(\.displayText).prefix(4)
            guard !texts.isEmpty else { return nil }
            return texts.prefix(3).joined(separator: ", ") + (values.count > 3 ? " +\(values.count - 3)" : "")
        case .object:
            return find(
                "displayName", "name", "title", "label", "plain_text", "text", "value", "summary", "login", "username", "email",
                "emailAddress"
            )?.displayText
        }
    }

    var isScalar: Bool {
        switch self {
        case .string, .int, .double, .bool: true
        case .null, .array, .object: false
        }
    }
}

/// URLs a widget may open or load. They come from outside, so only well-known kinds pass.
enum WebAddress {
    static func page(_ value: JSONValue?) -> URL? { page(value?.stringValue) }

    static func page(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.contains(where: \.isWhitespace),
            let url = URL(string: text), let scheme = url.scheme?.lowercased()
        else { return nil }
        if scheme == "obsidian" { return url }
        return ["https", "http"].contains(scheme) && url.host?.isEmpty == false ? url : nil
    }

    /// It may be loaded without a click, so it must be encrypted, or already be here.
    static func media(_ value: JSONValue?) -> URL? {
        InlinePictures.address(value?.stringValue) ?? page(value).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
    }
}

/// Dates in the many ways services write them.
struct DateReader: Sendable {
    var timeZone: TimeZone

    struct Moment: Hashable, Sendable {
        var date: Date
        var hasTime: Bool
    }

    func read(_ value: JSONValue?) -> Moment? {
        guard let value else { return nil }
        switch value {
        case .int, .double:
            return value.doubleValue.flatMap(epoch)
        case .string(let text):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Slack writes "1700000000.000200", and others put milliseconds in a string.
            if text.count >= 10, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let number = Double(text) {
                return epoch(number)
            }
            return iso(text) ?? english(text)
        case .object:
            let inner = value.find("dateTime", "date_time", "timestamp", "date", "start", "iso", "value")
            // The zone counts for a time that does not have its own.
            guard let zone = value.text("timeZone").flatMap(TimeZone.init(identifier:)),
                let local = DateReader(timeZone: zone).read(inner), local.hasTime
            else { return read(inner) }
            return local
        case .null, .bool, .array:
            return nil
        }
    }

    private func epoch(_ number: Double) -> Moment? {
        switch number {
        case 1e9..<1e10: Moment(date: Date(timeIntervalSince1970: number), hasTime: true)
        case 1e12..<1e13: Moment(date: Date(timeIntervalSince1970: number / 1000), hasTime: true)
        default: nil
        }
    }

    /// `2026-01-22`, `2026-01-22T10:30`, `2026-01-22 10:30:00.123-0300`…
    private func iso(_ text: String) -> Moment? {
        guard let match = text.prefix(40).wholeMatch(
            of: /(\d{4})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2})(?:[.,]\d+)?)?\s*(Z|z|UTC|[+-]\d{2}:?(?:\d{2})?)?)?/
        ) else { return nil }
        var parts = DateComponents()
        parts.year = Int(match.1)
        parts.month = Int(match.2)
        parts.day = Int(match.3)
        parts.hour = match.4.flatMap { Int($0) }
        parts.minute = match.5.flatMap { Int($0) }
        parts.second = match.6.flatMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = match.7.flatMap { offset(String($0)) } ?? timeZone
        parts.calendar = calendar
        guard parts.isValidDate, let date = calendar.date(from: parts) else { return nil }
        return Moment(date: date, hasTime: match.4 != nil)
    }

    /// `Jan 22, 2026`, `Jan 22, 2026 2:30 PM GMT-3`
    private func english(_ text: String) -> Moment? {
        guard let match = text.prefix(40).wholeMatch(
            of: /([A-Za-z]{3})[a-z]*\.? (\d{1,2}),? (\d{4})(?:,?\s+(?:at )?(\d{1,2}):(\d{2})\s*([AaPp])[Mm](?:\s*(?:GMT|UTC)([+-]\d{1,2})?)?)?/
        ) else { return nil }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let month = months.firstIndex(of: match.1.lowercased()) else { return nil }
        var parts = DateComponents()
        (parts.year, parts.month, parts.day) = (Int(match.3), month + 1, Int(match.2))
        if let hour = match.4.flatMap({ Int($0) }) {
            guard (1...12).contains(hour) else { return nil }
            parts.hour = hour % 12 + (match.6?.lowercased() == "p" ? 12 : 0)
            parts.minute = match.5.flatMap { Int($0) }
        }
        var calendar = Calendar(identifier: .gregorian)
        let hasZone = text.contains("GMT") || text.contains("UTC")
        calendar.timeZone = hasZone ? TimeZone(secondsFromGMT: (match.7.flatMap { Int($0) } ?? 0) * 3600) ?? timeZone : timeZone
        parts.calendar = calendar
        guard parts.isValidDate, let date = calendar.date(from: parts) else { return nil }
        return Moment(date: date, hasTime: match.4 != nil)
    }

    private func offset(_ text: String) -> TimeZone? {
        guard let sign = text.first, sign == "+" || sign == "-" else { return .gmt }
        let digits = text.filter(\.isNumber)
        guard let hours = Int(digits.prefix(2)) else { return nil }
        let minutes = Int(digits.dropFirst(2)) ?? 0
        return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (hours * 3600 + minutes * 60))
    }

    /// Short, and still right when the conversation is read next month: the time today, else the day.
    func short(_ moment: Moment, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let locale = AppLanguage.current.locale
        if moment.hasTime, calendar.isDate(moment.date, inSameDayAs: now) { return time(moment.date) }
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).day().month(.abbreviated)
        if calendar.component(.year, from: moment.date) != calendar.component(.year, from: now) { style = style.year() }
        return moment.date.formatted(style)
    }

    func time(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let style = Date.FormatStyle(locale: AppLanguage.current.locale, calendar: calendar, timeZone: timeZone)
        return date.formatted(style.hour().minute())
    }
}

/// The few things needed from the XML-like text some services answer with. Not an XML parser: the text is often
/// not valid XML.
enum Markup {
    struct Element {
        var attributes: [String: String]
        var body: String
    }

    static func elements(_ name: String, in text: String) -> [Element] {
        var elements: [Element] = []
        var rest = text[...]
        while let open = rest.range(of: "<\(name)") {
            let after = rest[open.upperBound...]
            guard let next = after.first else { break }
            guard next.isWhitespace || next == ">" || next == "/", let end = after.firstIndex(of: ">") else {
                rest = after
                continue
            }
            let head = after[..<end]
            let start = after.index(after: end)
            if head.hasSuffix("/") {
                elements.append(Element(attributes: attributes(String(head)), body: ""))
                rest = after[start...]
                continue
            }
            let close = after[start...].range(of: "</\(name)>")
            let body = after[start..<(close?.lowerBound ?? after.endIndex)]
            elements.append(Element(attributes: attributes(String(head)), body: String(body)))
            rest = close.map { after[$0.upperBound...] } ?? ""
        }
        return elements
    }

    static func body(_ name: String, in text: String) -> String? {
        elements(name, in: text).first.map { decoded($0.body).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func attributes(_ head: String) -> [String: String] {
        head.matches(of: /([A-Za-z_][\w:-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/).reduce(into: [:]) { all, match in
            all[String(match.1)] = decoded(String(match.2 ?? match.3 ?? ""))
        }
    }

    static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// Markdown without the tags mixed into it. Code stays as it is.
    static func plainMarkdown(_ text: String) -> String {
        let blocks = text.prefix(WidgetContext.documentLimit * 2).components(separatedBy: "```").enumerated().map { index, block in
            guard index.isMultiple(of: 2) else { return block }
            let linked = block.replacing(/<(mention-[a-z-]+|page|database)\b[^<>]*?\burl="([^"]+)"[^<>]*>([^<]+)<\/\1>/) {
                "[\($0.3)](\($0.2))"
            }
            return decoded(linked.replacing(/(`[^`\n]+`)|<\/?[a-zA-Z][a-zA-Z0-9_-]*(?:\s[^<>]*)?\/?>/) { $0.1.map(String.init) ?? "" })
        }
        let lines = blocks.joined(separator: "```").replacing(/\n[ \t]*\n(?:[ \t]*\n)+/, with: "\n\n")
        return lines.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
