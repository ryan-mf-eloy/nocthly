import Foundation
import NocthlyCore

/// What the arguments of an action say, as plain values, and which of them a drawing of these values leaves out.
///
/// An argument counts as shown only when the drawing has its whole value in readable characters. Whatever is
/// unknown, cut, invisible or changes the meaning of something shown stays in `missingKeys`.
nonisolated struct ActionDraft: Equatable {
    enum Content: Equatable {
        case message(String)
        case mail(Mail)
        case event(Event)
        case issue(Issue)
        case page(Page)
        case reminder(Reminder)
    }

    struct Line: Equatable {
        var label: String
        var value: String
    }

    struct Mail: Equatable {
        /// To, Cc and Bcc, as written.
        var recipients: [Line] = []
        var subject: String?
        var text: String?
    }

    struct Event: Equatable {
        var title: String?
        var start: Date
        /// `nil` when the action does not say it, or says something that is not on the same day.
        var end: Date?
        var isAllDay = false
        var people: [String] = []
        var place: String?
        var hasCall = false
        var text: String?
    }

    struct Issue: Equatable {
        var title: String
        var key: String?
        var state: String?
        var priority: Int?
        /// In a service whose numbers for priorities are not known.
        var priorityName: String?
        var kind: String?
        var branches: String?
        var labels: [String] = []
        var people: [String] = []
        var due: Due?
        var isPullRequest = false
        /// Markdown.
        var text: String?
    }

    struct Page: Equatable {
        var title: String?
        var emoji: String?
        /// Markdown.
        var text: String?
    }

    struct Reminder: Equatable {
        var title: String
        var due: Due?
        var text: String?
    }

    enum Due: Equatable {
        case moment(Date, hasTime: Bool)
        /// "every monday", which only the service understands.
        case words(String)
    }

    var content: Content
    /// The channel, the team, the repository: where it goes, as written.
    var target: String?
    /// It is written, but not sent.
    var isDraft = false
    /// Names of the top level of the arguments, in order.
    var missingKeys: [String] = []

    init?(serviceID: String?, toolName: String, arguments: JSONValue, calendar: Calendar = .current) {
        guard let kind = ActionKind(toolName: toolName, arguments: arguments), var values = ActionArguments(arguments) else { return nil }
        let isDraft = ActionKind.words(of: toolName).contains("draft")
        let result: (content: Content, target: String?)? = switch kind {
        case .message: Self.message(&values)
        case .mail: Self.mail(&values)
        case .event: Self.event(&values, calendar)
        case .issue(let isPullRequest): Self.issue(&values, serviceID, isPullRequest: isPullRequest, calendar)
        case .page: Self.page(&values)
        case .reminder: Self.reminder(&values, calendar)
        }
        guard let result else { return nil }
        content = result.content
        target = result.target
        self.isDraft = isDraft
        missingKeys = values.unseen
    }

    // MARK: Kinds

    private static func message(_ values: inout ActionArguments) -> (Content, String?)? {
        guard let text = values.text("text", "message", "content", "body", "markdown", "comment") else { return nil }
        let target = values.line(
            "channel", "channelName", "channelId", "to", "recipient", "chat", "chatId", "conversation", "user", "userId",
            "issueKey", "issueIdOrKey", "issueId", "issueNumber", "pullNumber", "pageId"
        )
        let repository = values.repository()
        return (.message(text), [repository, target].compactMap(\.self).joined(separator: " ").nonEmpty)
    }

    private static func mail(_ values: inout ActionArguments) -> (Content, String?)? {
        var mail = Mail()
        for (label, names) in [
            (L("Para", "To"), ["to", "toRecipients", "recipients", "recipient"]), ("Cc", ["cc", "ccRecipients"]),
            (L("Cco", "Bcc"), ["bcc", "bccRecipients"]),
        ] {
            if let people = values.people(names).nonEmpty { mail.recipients.append(Line(label: label, value: people.joined(separator: ", "))) }
        }
        mail.subject = values.line("subject", "title", limit: 240)
        mail.text = values.text("body", "text", "textBody", "plaintextBody", "message", "content", "markdown")
        guard mail.subject != nil || mail.text != nil else { return nil }
        return (.mail(mail), nil)
    }

    private static func event(_ values: inout ActionArguments, _ calendar: Calendar) -> (Content, String?)? {
        let zone = values.timeZone(calendar)
        guard let start = values.moment(
            ["start", "startTime", "startDateTime", "startDate", "startsAt", "dtstart"], zone: zone, calendar
        ) else { return nil }
        var event = Event(start: start.date, isAllDay: !start.hasTime)
        event.title = values.line("summary", "title", "name", "subject", limit: 240)
        event.end = values.end(["end", "endTime", "endDateTime", "endDate", "endsAt", "dtend"], after: start, zone: zone, calendar)
        values.see("allDay", "isAllDay") { $0 == .bool(event.isAllDay) }
        event.place = values.line("location", "where", "place", limit: 240)
        event.people = values.people(["attendees", "attendeeEmails", "guests", "invitees", "participants"])
        event.hasCall = values.see("addGoogleMeetUrl", "addGoogleMeet", "videoCall") { $0 == .bool(true) }
        event.text = values.text("description", "notes", "body", "details")
        // "primary" is a word for the service, not for the person.
        return (.event(event), values.line("calendarName", "calendar", "calendarId", unless: { $0 == "primary" }))
    }

    private static func issue(
        _ values: inout ActionArguments, _ serviceID: String?, isPullRequest: Bool, _ calendar: Calendar
    ) -> (Content, String?)? {
        guard let title = values.line("title", "summary", "name", "content", limit: 240) else { return nil }
        var issue = Issue(title: title, isPullRequest: isPullRequest)
        issue.key = values.line("id", "identifier", "key", unless: { $0.wholeMatch(of: /[A-Z][A-Z0-9]*-\d+/) == nil })
        issue.state = values.line("state", "status", "stateName", limit: 40)
        if serviceID == "linear" { issue.priority = values.number("priority", in: 0...4) }
        issue.priorityName = values.line("priority", "priorityName", limit: 40)
        issue.kind = values.line("issueTypeName", "issueType", "type", limit: 40)
        if isPullRequest {
            issue.branches = [values.line("head"), values.line("base")].compactMap(\.self).joined(separator: " → ").nonEmpty
        }
        issue.labels = values.names(["labels", "labelNames", "tags"])
        issue.people = values.people(["assignee", "assignees", "assigneeName"])
        issue.due = values.due(["dueDate", "due", "deadline", "dueString", "dueDateTime"], calendar)
        issue.text = values.markdown("description", "body", "notes", "text", "content")
        // The drawing is of something new.
        values.see("method", "action", "operation") { $0 == "create" }
        let place = [
            values.repository(), values.line("team", "teamName", "projectKey", "workspace"), values.line("project", "projectName", "list", "board"),
        ].compactMap(\.self)
        return (.issue(issue), place.joined(separator: " · ").nonEmpty)
    }

    private static func page(_ values: inout ActionArguments) -> (Content, String?)? {
        var page = Page()
        if let only = values.onlyItem("pages") {
            // Every page is inside one argument, so that is what is missing when anything of it is.
            guard var inner = ActionArguments(only.value) else { return nil }
            page = Self.page(from: &inner)
            if inner.unseen.isEmpty { values.see("pages") { _ in true } }
        } else {
            page = Self.page(from: &values)
        }
        guard page.title != nil || page.text != nil else { return nil }
        return (.page(page), values.line("path", "folder", "folderName", "notebook", "vault", "parent", limit: 120))
    }

    private static func page(from values: inout ActionArguments) -> Page {
        var page = Page()
        page.title = values.line("title", "name", "filename", "fileName", limit: 240) ?? values.titleProperty("properties")
        page.emoji = values.line("icon", "emoji", limit: 2, unless: { $0.count != 1 || $0.first?.isASCII != false })
        page.text = values.markdown("content", "markdown", "body", "text", "textContent")
        return page
    }

    private static func reminder(_ values: inout ActionArguments, _ calendar: Calendar) -> (Content, String?)? {
        guard let title = values.line("title", "name", "text", "content", limit: 240) else { return nil }
        let due = values.due(["due", "dueDate", "date", "remindAt", "time"], calendar)
        let text = values.text("notes", "description", "body")
        return (.reminder(Reminder(title: title, due: due, text: text)), values.line("list", "listName"))
    }
}

/// What a tool makes, from its name. Only things that come to exist have a drawing: one that changes or deletes would
/// look the same as one that creates.
nonisolated enum ActionKind: Equatable {
    case message, mail, event, page, reminder
    case issue(isPullRequest: Bool)

    init?(toolName: String, arguments: JSONValue) {
        let words = Set(Self.words(of: toolName))
        let makes: Set = ["create", "send", "post", "add", "new", "reply", "draft", "schedule", "save", "write", "insert", "compose"]
        let other: Set = [
            "delete", "remove", "edit", "archive", "unarchive", "cancel", "move", "get", "list", "search", "read", "find", "fetch",
            "query", "trash", "close", "merge", "rename", "convert", "duplicate", "undo", "react", "reaction",
        ]
        guard !words.isDisjoint(with: makes), words.isDisjoint(with: other) else { return nil }
        // "create_or_update" and "save" do both, and the drawing shows how it ends.
        guard !words.contains("update") || words.contains("create") else { return nil }

        let values = (arguments.objectValue ?? [:]).map { (name: ActionArguments.normalized($0.key), value: $0.value) }
        // "issue_write" says in an argument what it does.
        let operation = values.first { ["method", "action", "operation"].contains($0.name) && !$0.value.isNull }
        if let operation { guard let name = operation.value.stringValue, makes.contains(name.lowercased()) else { return nil } }

        let keys = Set(values.map(\.name))
        if words.contains("reminder") {
            self = .reminder
        } else if words.contains("event") {
            self = .event
        } else if words.contains("comment") {
            self = .message
        } else if !words.isDisjoint(with: ["email", "mail", "gmail"])
            || keys.contains("subject") && !words.isDisjoint(with: ["message", "draft", "send", "reply", "thread"]) {
            self = .mail
        } else if !words.isDisjoint(with: ["message", "dm"]) || words.isSuperset(of: ["reply", "thread"]) {
            self = .message
        } else if words.isSuperset(of: ["pull", "request"]) || words.contains("pr") {
            self = .issue(isPullRequest: true)
        } else if !words.isDisjoint(with: ["issue", "task", "ticket", "todo"]) {
            self = .issue(isPullRequest: false)
        } else if !words.isDisjoint(with: ["page", "note", "document", "doc"]) || words.contains("file") && Self.isMarkdown(values) {
            self = .page
        } else {
            return nil
        }
    }

    /// Drawn as a page, any other file would lose its asterisks, its indentation and its lines.
    private static func isMarkdown(_ values: [(name: String, value: JSONValue)]) -> Bool {
        let names = values.filter { ["path", "filepath", "filename", "name", "title"].contains($0.name) }.compactMap(\.value.stringValue)
        return names.contains { [".md", ".markdown"].contains { [name = $0.lowercased()] in name.hasSuffix($0) } }
    }

    /// "chat_postMessages" is chat, post, message.
    static func words(of name: String) -> [String] {
        var words = [""]
        var previous: Character = " "
        for character in name {
            if !character.isLetter {
                words.append("")
            } else {
                if character.isUppercase, previous.isLowercase { words.append("") }
                words[words.count - 1] += character.lowercased()
            }
            previous = character
        }
        return words.filter { !$0.isEmpty }.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
    }
}

/// Hands out arguments, and keeps count of those that were not seen whole.
nonisolated struct ActionArguments {
    struct Moment: Equatable {
        var date: Date
        var hasTime: Bool
    }

    private static let textLimit = 1000
    private static let lineLimit = 18

    private var values: [(key: String, name: String, value: JSONValue)]

    init?(_ arguments: JSONValue) {
        guard let object = arguments.objectValue, !object.isEmpty else { return nil }
        // Sorted, so that two spellings of one name always give the same answer.
        values = object.filter { !$0.value.isNull }.sorted { $0.key < $1.key }.map { ($0.key, Self.normalized($0.key), $0.value) }
    }

    var unseen: [String] { values.map(\.key) }

    /// "channel_id" and "channelId" are the same name.
    static func normalized(_ key: String) -> String { key.lowercased().filter { $0 != "_" && $0 != "-" && $0 != " " } }

    private func index(_ names: [String]) -> Int? {
        names.lazy.map(Self.normalized).compactMap { name in values.firstIndex { $0.name == name } }.first
    }

    // MARK: One line

    /// A short value, for one line. Opaque ids are left for the list of what is missing.
    mutating func line(_ names: String..., limit: Int = 80, unless isOpaque: (String) -> Bool = Self.isOpaque) -> String? {
        guard let index = index(names) else { return nil }
        let written: String
        switch values[index].value {
        case .string(let text): written = text
        case .int, .double: written = values[index].value.jsonString
        default: return nil
        }
        guard !written.allSatisfy(\.isWhitespace), !isOpaque(written) else { return nil }
        let shown = ActionText.shown(written)
        if shown == written, written.count <= limit, !written.contains(where: \.isNewline) {
            values.remove(at: index)
            return written
        }
        return ActionText.cut(shown.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: limit)
    }

    static func isOpaque(_ text: String) -> Bool {
        text.count >= 20 && !text.contains(where: \.isWhitespace) && !text.contains("@") && !text.contains("/")
            && text.contains(where: \.isNumber) && text.contains(where: \.isLetter)
    }

    mutating func number(_ name: String, in range: ClosedRange<Int>) -> Int? {
        guard let index = index([name]), let number = values[index].value.intValue, range.contains(number),
              values[index].value == .int(number)
        else { return nil }
        values.remove(at: index)
        return number
    }

    mutating func repository() -> String? {
        // Names of repositories can be long and have numbers in them.
        let isOpaque = { (_: String) in false }
        if let name = line("repository", "repoName", "nameWithOwner", unless: isOpaque) { return name }
        // Both are seen, or none.
        var both = self
        guard let owner = both.line("owner", unless: isOpaque), let name = both.line("repo", unless: isOpaque) else {
            return line("repo", unless: isOpaque)
        }
        self = both
        return "\(owner)/\(name)"
    }

    /// Takes away an argument that says what the drawing says anyway.
    @discardableResult
    mutating func see(_ names: String..., where isSaid: (JSONValue) -> Bool) -> Bool {
        guard let index = index(names), isSaid(values[index].value) else { return false }
        values.remove(at: index)
        return true
    }

    // MARK: Text

    /// A text drawn exactly as it is written.
    mutating func text(_ names: String...) -> String? { text(names) { _ in true } }

    /// A text drawn as Markdown. What the drawing would hide, such as the address behind a word, counts as missing.
    mutating func markdown(_ names: String...) -> String? { text(names, isWhole: ActionText.isWhole(markdown:)) }

    private mutating func text(_ names: [String], isWhole: (String) -> Bool) -> String? {
        guard let index = index(names), let written = values[index].value.stringValue, !written.allSatisfy(\.isWhitespace) else { return nil }
        let shown = ActionText.shown(written)
        let lines = shown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard shown.count <= Self.textLimit, lines.count <= Self.lineLimit else {
            return ActionText.cut(lines.prefix(Self.lineLimit).joined(separator: "\n"), to: Self.textLimit, always: true)
        }
        if shown == written, isWhole(written) { values.remove(at: index) }
        return shown
    }

    // MARK: Lists

    /// Names, or one string with all of them.
    mutating func names(_ names: [String], limit: Int = 12) -> [String] {
        guard let index = index(names) else { return [] }
        return list(at: index, limit: limit) { $0.stringValue }
    }

    /// People with everything that tells who they are: the address is never left out in favour of a name.
    mutating func people(_ names: [String], limit: Int = 12) -> [String] {
        guard let index = index(names) else { return [] }
        return list(at: index, limit: limit) { value in
            if let text = value.stringValue { return text }
            guard let object = value.objectValue else { return nil }
            let known = object.filter { !$0.value.isNull }
            let address = known.first { ["email", "emailaddress", "address"].contains(Self.normalized($0.key)) }
            let name = known.first { ["name", "displayname"].contains(Self.normalized($0.key)) }
            guard known.count == [address, name].compactMap(\.self).count else { return nil }
            return switch (name?.value.stringValue, address?.value.stringValue) {
            case (let name?, let address?): "\(name) <\(address)>"
            case (let name?, nil) where address == nil: name
            case (nil, let address?) where name == nil: address
            default: nil
            }
        }
    }

    private mutating func list(at index: Int, limit: Int, _ read: (JSONValue) -> String?) -> [String] {
        let items = values[index].value.arrayValue ?? [values[index].value]
        let read = items.map(read)
        let shown = read.compactMap { $0.map(ActionText.shown) }.filter { !$0.allSatisfy(\.isWhitespace) }
        let isWhole = items.count <= limit && shown.count == items.count
            && zip(read, shown).allSatisfy { $0 == $1 && $1.count <= 120 && !$1.contains(where: \.isNewline) }
        if isWhole { values.remove(at: index) }
        return shown.prefix(limit).map { ActionText.cut($0.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: 120) }
    }

    /// The one item of a list of one.
    func onlyItem(_ name: String) -> (index: Int, value: JSONValue)? {
        guard let index = index([name]), let items = values[index].value.arrayValue, items.count == 1 else { return nil }
        return (index, items[0])
    }

    /// `{"title": "Roteiro"}`
    mutating func titleProperty(_ name: String) -> String? {
        guard let index = index([name]), let properties = values[index].value.objectValue,
              let title = properties.first(where: { ["title", "name"].contains(Self.normalized($0.key)) })?.value.stringValue
        else { return nil }
        let shown = ActionText.shown(title)
        if properties.count == 1, shown == title, title.count <= 240, !title.contains(where: \.isNewline) { values.remove(at: index) }
        return ActionText.cut(shown, to: 240)
    }

    // MARK: Dates

    /// The zone that times without one are in. It is seen when the clock on the screen says the same.
    mutating func timeZone(_ calendar: Calendar) -> TimeZone {
        guard let index = index(["timeZone", "tz"]), let zone = values[index].value.stringValue.flatMap(TimeZone.init(identifier:)) else {
            return calendar.timeZone
        }
        if zone.identifier == calendar.timeZone.identifier { values.remove(at: index) }
        return zone
    }

    mutating func moment(_ names: [String], zone: TimeZone, _ calendar: Calendar) -> Moment? {
        guard let index = index(names), let read = Self.moment(values[index].value, zone: zone, calendar) else { return nil }
        if read.isWhole { values.remove(at: index) }
        return read.moment
    }

    /// The end, when it is on the day of the start. Services do not agree on whether the last of several days counts.
    mutating func end(_ names: [String], after start: Moment, zone: TimeZone, _ calendar: Calendar) -> Date? {
        if let index = index(names), let read = Self.moment(values[index].value, zone: zone, calendar) {
            guard read.moment.hasTime == start.hasTime, calendar.isDate(read.moment.date, inSameDayAs: start.date),
                  read.moment.date > start.date || !start.hasTime
            else { return nil }
            if read.isWhole { values.remove(at: index) }
            return read.moment.date
        }
        // How long it takes is seen only when its end is.
        guard start.hasTime, let index = index(["durationMinutes"]), let minutes = values[index].value.intValue, 1...1440 ~= minutes else { return nil }
        let end = start.date.addingTimeInterval(Double(minutes) * 60)
        guard calendar.isDate(end, inSameDayAs: start.date) else { return nil }
        values.remove(at: index)
        return end
    }

    mutating func due(_ names: [String], _ calendar: Calendar) -> ActionDraft.Due? {
        if let moment = moment(names, zone: calendar.timeZone, calendar) { return .moment(moment.date, hasTime: moment.hasTime) }
        guard let index = index(names), let text = values[index].value.stringValue else { return nil }
        let shown = ActionText.shown(text)
        guard !shown.allSatisfy(\.isWhitespace) else { return nil }
        if shown == text, text.count <= 60, !text.contains(where: \.isNewline) { values.remove(at: index) }
        return .words(ActionText.cut(shown.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: 60))
    }

    /// `2026-01-22`, `2026-01-22T15:30-03:00`, or an object around one of them.
    private static func moment(_ value: JSONValue, zone: TimeZone, _ calendar: Calendar) -> (moment: Moment, isWhole: Bool)? {
        if let object = value.objectValue {
            let known = object.filter { !$0.value.isNull }
            guard let inner = known.first(where: { ["datetime", "date"].contains(normalized($0.key)) }) else { return nil }
            let named = known.first { normalized($0.key) == "timezone" }
            let innerZone = named?.value.stringValue.flatMap(TimeZone.init(identifier:))
            guard let read = moment(inner.value, zone: innerZone ?? zone, calendar) else { return nil }
            let isPlain = known.count == (named == nil ? 1 : 2) && (named == nil || innerZone?.identifier == calendar.timeZone.identifier)
            return (read.moment, read.isWhole && isPlain)
        }
        guard let text = value.stringValue, let match = text.wholeMatch(
            of: /(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?/
        ) else { return nil }
        var parts = DateComponents()
        (parts.year, parts.month, parts.day) = (Int(match.1), Int(match.2), Int(match.3))
        (parts.hour, parts.minute) = (match.4.flatMap { Int($0) }, match.5.flatMap { Int($0) })
        parts.second = match.6.flatMap { Int($0) }
        var gregorian = Calendar(identifier: .gregorian)
        // A day without a time is that day wherever one is.
        gregorian.timeZone = match.4 == nil ? calendar.timeZone : match.7.flatMap { offset($0) } ?? zone
        parts.calendar = gregorian
        guard parts.isValidDate, let date = gregorian.date(from: parts) else { return nil }
        // Seconds are not on the screen.
        return (Moment(date: date, hasTime: match.4 != nil), (parts.second ?? 0) == 0)
    }

    private static func offset(_ text: Substring) -> TimeZone? {
        let digits = text.filter(\.isNumber)
        guard digits.count == 4, let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)) else { return .gmt }
        return TimeZone(secondsFromGMT: (text.hasPrefix("-") ? -1 : 1) * (hours * 3600 + minutes * 60))
    }
}

/// Which characters a person really sees.
nonisolated enum ActionText {
    /// Characters that nobody sees could carry a message, or turn the order of the others around. Each one becomes a
    /// mark that shows there is something.
    static func shown(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            let scalars = Array(character.unicodeScalars)
            for (index, scalar) in scalars.enumerated() {
                let isPart = isPartOfEmoji(index, scalars)
                result.unicodeScalars.append(isHidden(scalar) && !isPart ? "\u{FFFD}" : scalar)
            }
        }
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\n", "\r", "\t", " ", "\u{A0}", "\u{202F}", "\u{3000}": false
        // An empty pattern of dots.
        case "\u{2800}": true
        default:
            [.control, .format, .privateUse, .surrogate, .unassigned, .spaceSeparator, .lineSeparator, .paragraphSeparator]
                .contains(scalar.properties.generalCategory) || scalar.properties.isDefaultIgnorableCodePoint
        }
    }

    /// One joiner between two pictures, and one mark that makes a picture colourful. More of them would be a code.
    private static func isPartOfEmoji(_ index: Int, _ scalars: [Unicode.Scalar]) -> Bool {
        guard let first = scalars.first, first.properties.isEmoji, index > 0 else { return false }
        let previous = scalars[index - 1]
        return switch scalars[index] {
        case "\u{FE0F}": !isHidden(previous)
        case "\u{200D}": previous != "\u{200D}" && index + 1 < scalars.count && scalars[index + 1].properties.isEmoji
        default: false
        }
    }

    static func cut(_ text: String, to limit: Int, always: Bool = false) -> String {
        text.count > limit || always ? text.prefix(limit).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : text
    }

    /// Whether Markdown shows every letter and number of its source without scrolling. An address behind a word, the
    /// name of a language or a tag would not be there.
    static func isWhole(markdown: String) -> Bool {
        let blocks = MarkdownParser.blocks(from: markdown)
        return !blocks.contains(where: scrolls) && letters(markdown) == letters(blocks.map(visible).joined(separator: " "))
    }

    private static func letters(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isWhitespace && !($0.isASCII && !Character($0).isLetter && !Character($0).isNumber) }))
    }

    /// Code and tables may be wider than the drawing.
    private static func scrolls(_ block: MarkdownBlock) -> Bool {
        switch block {
        case .code, .table, .image: true
        case .quote(let blocks): blocks.contains(where: scrolls)
        case .list(let list): list.items.contains { $0.blocks.contains(where: scrolls) }
        case .heading, .paragraph, .rule: false
        }
    }

    private static func visible(_ block: MarkdownBlock) -> String {
        switch block {
        case .heading(_, let text), .paragraph(let text): text.plain
        case .quote(let blocks): blocks.map(visible).joined(separator: " ")
        case .list(let list):
            list.items.enumerated().map { index, item in
                let mark = list.start.map { String($0 + index) } ?? (item.isChecked == true ? "x" : "")
                return ([mark] + item.blocks.map(visible)).joined(separator: " ")
            }.joined(separator: " ")
        case .code(_, let code): code
        case .image(let alt, _): alt
        case .table, .rule: ""
        }
    }
}

nonisolated extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}

nonisolated extension Array {
    fileprivate var nonEmpty: Self? { isEmpty ? nil : self }
}
