import Foundation
import NocthlyCore

/// Mail: searches, conversations and single messages.
enum MailMapper {
    static func gmail(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let threads = json.items("threads", "drafts", "results") {
            let areThreads = json.items("threads") != nil
            return context.list(threads.compactMap { item in
                guard var row = row(ofThread: item, context) else { return nil }
                if areThreads { context.mark(&row, as: Things.mail(thread: item.find("threadId", "id")?.stringValue, messages: nil, context)) }
                return row
            }, place: context.place(nil))
        }
        if let messages = json.items("messages") { return conversation(messages, json, context) }
        let message = json.find("message", "draft") ?? json
        var made = page(message, context)
        if json.find("draft") == nil, var row = made?.about {
            context.mark(&row, as: Things.mail(thread: message.find("threadId")?.stringValue, messages: nil, context))
            made?.about = row
        }
        return made
    }

    /// From any service, when most of `items` have a subject and somebody who sent them.
    static func list(_ items: [JSONValue], _ context: WidgetContext) -> WidgetModel? {
        let rows = items.filter(isMail).compactMap { row(ofThread: $0, context) }
        guard !rows.isEmpty, rows.count * 2 >= items.count else { return nil }
        return context.list(rows, place: context.place(nil))
    }

    static func isMail(_ item: JSONValue) -> Bool { item.has("subject") && item.find("from", "sender") != nil }

    static func page(_ message: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let body = message.find("plaintextBody", "body", "textBody", "text", "snippet", "bodyPreview") else { return nil }
        guard let text = body.stringValue ?? body.text("content"), let subject = message.text("subject") else { return nil }
        let row = row(message, subject: subject, text: nil, context)
        // Mail is plain text: a line that starts with # or - is not a heading or a list.
        return context.page(row, text, place: "")
    }

    private static func conversation(_ messages: [JSONValue], _ json: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        let all = messages
        let messages = messages.suffix(WidgetContext.rowLimit)
        // Together they are as long as one document.
        let limit = max(400, min(6000, WidgetContext.documentLimit / max(messages.count, 1)))
        let rows = messages.compactMap { item -> WidgetModel.Row? in
            guard let body = item.find("plaintextBody", "body", "snippet")?.stringValue, !body.allSatisfy(\.isWhitespace) else { return nil }
            let text = context.clipped(body.trimmingCharacters(in: .whitespacesAndNewlines), limit)
            var row = row(item, subject: item.text("sender", "from").map(name) ?? "", text: text, context)
            row.subtitle = context.clipped(text, 400)
            return row
        }
        var made = context.thread(rows, title: messages.first?.text("subject"), url: GenericMapper.page(json), place: "")
        if let thing = Things.mail(thread: json.find("threadId", "id")?.stringValue, messages: all, context), let title = made?.title {
            var about = WidgetModel.Row(id: thing.id, title: title, url: made?.openURL)
            context.mark(&about, as: thing)
            made?.about = about
        }
        return made
    }

    /// A conversation as one row: the first subject, the last message.
    private static func row(ofThread item: JSONValue, _ context: WidgetContext) -> WidgetModel.Row? {
        let messages = item.items("messages") ?? []
        let last = messages.last ?? item.find("message") ?? item
        let subject = item.text("subject") ?? messages.first?.text("subject") ?? last.text("subject")
        let snippet = (last.text("snippet", "bodyPreview", "plaintextBody", "body", "preview") ?? item.text("snippet"))
            .map { context.clipped(Markup.decoded($0), 160) }
        guard subject != nil || snippet != nil else { return nil }
        var row = row(last, subject: subject ?? L("(sem assunto)", "(no subject)"), text: snippet, context)
        row.id = item.text("threadId", "id") ?? row.id
        row.url = GenericMapper.page(item) ?? row.url
        if case .mail(var mail)? = row.detail {
            mail.isUnread = mail.isUnread || messages.contains(where: isUnread)
            row.detail = .mail(mail)
            row.subtitle = [mail.sender, snippet].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return row
    }

    private static func row(_ item: JSONValue, subject: String, text: String?, _ context: WidgetContext) -> WidgetModel.Row {
        let time = item.find("date", "internalDate", "receivedAt", "receivedDateTime", "sentAt")
        let sender = item.text("sender", "from").map(name) ?? ""
        return .init(
            id: item.text("id", "messageId") ?? "", title: subject, subtitle: sender.isEmpty ? text : sender, trailing: context.when(time),
            symbol: "envelope", url: GenericMapper.page(item), date: context.date(time), detail: .mail(.init(
                sender: context.clipped(sender, 80), recipients: recipients(item).map { context.clipped($0, 60) }, text: text, isUnread: isUnread(item),
                attachments: (item.items("attachments", "files") ?? []).prefix(8)
                    .compactMap { $0.text("filename", "fileName", "name", "title") ?? $0.stringValue }.map { context.clipped($0, 80) }
            ))
        )
    }

    private static func recipients(_ item: JSONValue) -> [String] {
        guard let value = item.find("toRecipients", "to", "recipients") else { return [] }
        let people = value.list?.compactMap(\.displayText) ?? split(value.stringValue ?? "")
        return people.prefix(8).map(name)
    }

    /// `"Alves, Marina" <marina@example.com>, theo@example.com` is two people.
    private static func split(_ text: String) -> [String] {
        var people = [""]
        var isQuoted = false
        for character in text.prefix(2000) {
            if character == "\"" { isQuoted.toggle() }
            if character == ",", !isQuoted { people.append("") } else { people[people.count - 1].append(character) }
        }
        return people.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func isUnread(_ item: JSONValue) -> Bool {
        if let isRead = item.find("isRead", "read", "seen")?.boolValue { return !isRead }
        if let isUnread = item.find("isUnread", "unread")?.boolValue { return isUnread }
        return (item.items("labelIds", "labels", "systemLabels") ?? []).contains { $0.displayText?.uppercased() == "UNREAD" }
    }

    /// `Marina Alves <marina@example.com>` → `Marina Alves`.
    static func name(_ text: String) -> String {
        let name = text.prefix { $0 != "<" }.trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        return name.isEmpty ? text.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) : name
    }
}
