import Foundation
import NocthlyCore

/// Meetings and their notes.
enum MeetingMapper {
    static func granola(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        if let json = payload.json {
            if let transcript = json.find("transcript", "text") {
                let text = transcript.stringValue ?? transcript.arrayValue.map { lines in
                    lines.compactMap { line in
                        guard let said = line.text("text", "content") else { return nil }
                        return line.text("speaker", "source").map { "**\($0):** \(said)" } ?? said
                    }.joined(separator: "\n\n")
                }
                if let text, !text.isEmpty { return page(row(json, notes: nil, index: 0, context), text, context) }
            }
            guard let meetings = json.items("meetings", "results", "documents", "notes") ?? json.list else {
                return notes(of: json).map { page(row(json, notes: $0, index: 0, context), $0, context) }
            }
            let known = meetings.filter { $0.objectValue != nil }
            if known.count == 1, let notes = notes(of: known[0]) { return page(row(known[0], notes: notes, index: 0, context), notes, context) }
            return context.list(known.enumerated().map { row($1, notes: notes(of: $1), index: $0, context) }, place: context.place(nil))
        }
        let meetings = Markup.elements("meeting", in: payload.text)
        guard !meetings.isEmpty else { return nil }
        if meetings.count == 1, let notes = notes(inside: meetings[0].body) {
            return page(row(meetings[0], notes: notes, index: 0, context), notes, context)
        }
        return context.list(
            meetings.prefix(WidgetContext.rowLimit).enumerated().map { row($1, notes: notes(inside: $1.body), index: $0, context) },
            place: context.place(nil)
        )
    }

    private static func page(_ row: WidgetModel.Row, _ text: String, _ context: WidgetContext) -> WidgetModel {
        context.page(row, text, place: "")
    }

    // MARK: Reading

    private static func row(_ item: JSONValue, notes: String?, index: Int, _ context: WidgetContext) -> WidgetModel.Row {
        var row = GenericMapper.row(item, index: index, context)
        let time = item.find("meeting_at", "date", "start", "created_at")
        let people = item.names("participants", "known_participants", "attendees", limit: 12)
        row.title = item.text("title", "name") ?? L("Reunião", "Meeting")
        row.subtitle = item.text("participants", "known_participants", "attendees") ?? row.subtitle
        row.trailing = context.when(time) ?? row.trailing
        row.date = context.date(time)
        row.symbol = "waveform"
        row.detail = .meeting(meeting(
            people: people.count == 1 ? names(in: people[0]) : people, notes: notes, minutes: item.intValue(of: "durationMinutes", "duration_minutes")
        ))
        return row
    }

    private static func row(_ item: Markup.Element, notes: String?, index: Int, _ context: WidgetContext) -> WidgetModel.Row {
        let time = (item.attributes["date"] ?? item.attributes["meeting_at"]).map { JSONValue.string($0) }
        let people = Markup.body("known_participants", in: item.body)
        return .init(
            id: item.attributes["id"] ?? "\(index)", title: item.attributes["title"] ?? L("Reunião", "Meeting"),
            subtitle: people.map { JSONValue.string($0) }?.displayText, trailing: context.when(time) ?? time?.stringValue, symbol: "waveform",
            url: WebAddress.page(item.attributes["url"]), date: context.date(time),
            detail: .meeting(meeting(people: people.map(names) ?? [], notes: notes, minutes: nil))
        )
    }

    private static func meeting(people: [String], notes: String?, minutes: Int?) -> WidgetModel.Meeting {
        let counts = notes.map(count)
        return .init(people: people, decisions: counts?.decisions, tasks: counts?.tasks, minutes: minutes)
    }

    private static func notes(of item: JSONValue) -> String? {
        guard let notes = item.find("summary", "notes", "summary_markdown", "enhanced_notes", "content")?.stringValue,
            notes.count > 80 || notes.contains(where: \.isNewline)
        else { return nil }
        return Markup.plainMarkdown(notes)
    }

    private static func notes(inside body: String) -> String? {
        for name in ["summary", "enhanced_notes", "notes", "private_notes", "transcript"] {
            if let text = Markup.body(name, in: body) { return Markup.plainMarkdown(text) }
        }
        return nil
    }

    /// `Marina Alves (note creator) from Acme <marina@acme.com>, Theo Brandt` is Marina Alves and Theo Brandt.
    static func names(in text: String) -> [String] {
        let bare = text.prefix(2000).replacing(/\([^)]*\)|<[^>]*>/, with: "")
        return bare.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline }).prefix(12).compactMap { person in
            let name = person.replacing(/\s+from\s+.*/, with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return name.isEmpty ? nil : String(name.prefix(60))
        }
    }

    /// What was decided and what is left to do, from the bullets below headings that say so.
    static func count(_ notes: String) -> (decisions: Int?, tasks: Int?) {
        enum Section { case decisions, tasks }
        var section: Section?
        var counts: [Section: Int] = [:]
        for line in notes.split(whereSeparator: \.isNewline) {
            let isIndented = line.first?.isWhitespace == true
            let line = line.trimmingCharacters(in: .whitespaces)
            let isBullet = line.firstMatch(of: /^(?:[-*+•]|\d{1,2}[.)])\s+\S/) != nil
            if !isBullet {
                guard line.hasPrefix("#") || line.hasPrefix("**") || line.hasSuffix(":") else { continue }
                let words = line.lowercased()
                section = if words.contains(/decis|decid/) { .decisions } else if words.contains(/action item|next step|to-?do|task|tarefa|próximos passos|pendência|ações/) {
                    .tasks
                } else { nil }
            } else if line.contains(/^[-*+] \[[ xX]?\]/) {
                counts[.tasks, default: 0] += 1
            } else if !isIndented, let section {
                counts[section, default: 0] += 1
            }
        }
        return (counts[.decisions], counts[.tasks])
    }
}
