import Foundation
import NocthlyCore

/// Messages of a chat: who, when, what, and how the others took it.
enum ChatMapper {
    typealias Reaction = WidgetModel.Message.Reaction

    static func slack(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        let channel = context.call.arguments.text("channel_name", "channel")
        if let messages = payload.json?.items("messages", "results", "matches") ?? payload.json?.list {
            return thread(messages.compactMap { row($0, context) }, channel: channel, context)
        }
        let text = payload.json?.find("results", "messages", "result", "text")?.stringValue ?? payload.text
        guard !text.isEmpty else { return nil }
        return thread(slackMessages(text, context), channel: channel, context)
    }

    /// From any service, when most of `items` are somebody saying something.
    static func list(_ items: [JSONValue], _ context: WidgetContext) -> WidgetModel? {
        let rows = items.filter { $0.find("subject", "title") == nil && $0.has("ts", "timestamp", "date", "createdAt", "sentAt", "time") }
            .compactMap { author(of: $0) == nil ? nil : row($0, context) }
        guard !rows.isEmpty, rows.count * 2 >= items.count else { return nil }
        return thread(rows, channel: context.call.arguments.text("channel_name", "channel"), context)
    }

    /// In the order people wrote, however the service sorted them. The newest stay when they do not all fit.
    private static func thread(_ rows: [WidgetModel.Row], channel: String?, _ context: WidgetContext) -> WidgetModel? {
        let channels = Set(rows.compactMap { if case .message(let message)? = $0.detail { message.channel } else { nil } })
        let place = channels.count == 1 ? channels.first : channels.isEmpty ? channel : nil
        let isOneConversation = channels.count <= 1 && rows.allSatisfy { $0.date != nil }
        let rows = isOneConversation
            ? Array(rows.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }.suffix(WidgetContext.rowLimit)) : rows
        var made = context.thread(rows, title: place, place: context.place(place))
        // One thread is answered once, below it. In a channel, each message has its own.
        if let thing = Things.message(stamp: nil, context), let title = made?.title {
            var about = WidgetModel.Row(id: thing.id, title: title)
            context.mark(&about, as: thing)
            made?.about = about
            if case .thread(let rows)? = made?.content { made?.content = .thread(rows.map { row in
                var row = row
                (row.thing, row.actions) = (nil, nil)
                return row
            }) }
        }
        return made
    }

    // MARK: Data

    private static func author(of item: JSONValue) -> String? {
        item.text("user_name", "username", "real_name", "author", "user", "sender", "from")
    }

    private static func row(_ item: JSONValue, _ context: WidgetContext) -> WidgetModel.Row? {
        guard let text = item.find("text", "content", "message", "body")?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { return nil }
        let time = item.find("ts", "message_ts", "timestamp", "date", "createdAt", "sentAt", "time")
        let image = item.find("user_profile", "author", "user", "sender")?.find("image_48", "image_72", "avatarUrl", "avatar_url", "avatar")
        let reactions = (item.items("reactions") ?? []).prefix(12).compactMap { value -> Reaction? in
            guard let name = value.text("emoji", "name", "content", "reaction") else { return nil }
            let count = value.intValue(of: "count", "totalCount") ?? value.items("users")?.count ?? 1
            return count > 0 ? Reaction(emoji(named: name), min(count, 9999)) : nil
        }
        var row = WidgetModel.Row(
            id: item.text("ts", "message_ts", "id") ?? "", title: author(of: item) ?? context.connection.name,
            subtitle: slackText(text, names: [:]), trailing: context.when(time), imageURL: WebAddress.media(image), url: GenericMapper.page(item),
            date: context.date(time), detail: .message(.init(
                channel: item.text("channel_name", "channelName").map(channelName), reactions: reactions,
                replies: item.intValue(of: "reply_count", "replyCount", "replies")
            ))
        )
        if let stamp = item.find("thread_ts", "ts", "message_ts")?.stringValue { context.mark(&row, as: Things.message(stamp: stamp, context)) }
        return row
    }

    private static func channelName(_ name: String) -> String { name.hasPrefix("#") || name.contains(" ") ? name : "#" + name }

    // MARK: Slack's text

    /// Slack answers in Markdown: a block of `Key: value` lines for each message, then its text.
    private static func slackMessages(_ text: String, _ context: WidgetContext) -> [WidgetModel.Row] {
        var rows: [WidgetModel.Row] = []
        var channel: String?
        var author: String?
        var fields: [String: String] = [:]
        var body: [String] = []
        // After "Text:" only a separator ends the message. What people write may look like a field.
        var isText = false
        let names = slackNames(text)

        func finish() {
            defer { (author, fields, body, isText) = (nil, [:], [], false) }
            guard let author else { return }
            let said = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let time = fields["time"] ?? fields["date"] ?? fields["message_ts"]
            var row = WidgetModel.Row(
                id: fields["message_ts"] ?? "", title: author, subtitle: said.isEmpty ? nil : slackText(said, names: names),
                trailing: time.map { slackTime($0, stamp: fields["message_ts"], context) },
                url: fields["permalink"].flatMap(slackLink),
                date: context.date(fields["message_ts"].map { .string($0) }) ?? context.date(time.map { .string($0) }),
                detail: .message(.init(
                    channel: channel, reactions: reactions(fields["reactions"] ?? ""), replies: replies(fields["thread"] ?? fields["replies"])
                ))
            )
            if let stamp = fields["message_ts"] { context.mark(&row, as: Things.message(stamp: stamp, context)) }
            rows.append(row)
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) where rows.count < WidgetContext.rowLimit * 4 {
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
                of: /\*{0,2}(Channel|Time|Date|Message_ts|Message TS|Permalink|Participants|Reactions|Files|Thread|Replies|Text)(?::\*{0,2}|\*{2}:)\s*(.*)/
                    .ignoresCase()
            ) {
                let key = match.1.lowercased().replacingOccurrences(of: " ", with: "_")
                let value = String(match.2)
                if key == "channel" {
                    if author != nil { finish() }
                    channel = slackName(value)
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
        return rows
    }

    /// `Marina Alves <@U1> (ID: U1)` → `Marina Alves`.
    private static func slackName(_ text: String) -> String {
        let name = text.replacing(/<[@#][^>]*>|\(\s*(?:ID:)?\s*[A-Z0-9]{6,}\s*\)|\(<@[^)]*\)/, with: "")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? text : name
    }

    /// Who wrote here, by their id, so that a mention has a name.
    private static func slackNames(_ text: String) -> [String: String] {
        text.prefix(200_000).matches(of: /(?:From|User|Author):\*{0,2}[ \t]*([^<\n]{1,60}?)[ \t]*<@(U[A-Z0-9]+)>/).reduce(into: [:]) { names, match in
            names[String(match.2)] = String(match.1)
        }
    }

    /// `<https://a.b|label>` → `label`, `<@U1|Theo>` → `@Theo`, `:tada:` → its picture.
    private static func slackText(_ text: String, names: [String: String]) -> String {
        let plain = text.replacing(/<([@#!]?)([^<>|]+)(?:\|([^<>]*))?>/) { match in
            let mark = match.1 == "!" ? "@" : String(match.1)
            // A mention is one word, so that it stands out whole.
            let known = names[String(match.2)].map { $0.split(separator: " ").first.map(String.init) ?? $0 }
            return mark + (match.3.map(String.init) ?? known ?? String(match.2))
        }
        return Markup.decoded(plain.replacing(/:([a-z0-9_+-]{2,40}):/) { match in emojis[String(match.1)] ?? String(match.0) })
    }

    private static func slackTime(_ text: String, stamp: String?, _ context: WidgetContext) -> String {
        // The stamp is exact. The text has the time zone of whoever wrote it.
        context.when(stamp.map { .string($0) }) ?? context.when(.string(text)) ?? context.clipped(text, 24)
    }

    private static func slackLink(_ text: String) -> URL? {
        WebAddress.page(text.firstMatch(of: /https:\/\/[^\s)>|]+/).map { String($0.0) })
    }

    /// `thumbsup (3), :tada: (1)`
    private static func reactions(_ text: String) -> [Reaction] {
        text.prefix(400).matches(of: /:?([\p{L}\p{N}_+'-]+|[^\s\w,():]+):?(?:::[a-z0-9-]+:)?\s*(?:\((\d{1,4})\)|[x×](\d{1,4}))/).prefix(12).compactMap { match in
            (match.2 ?? match.3).flatMap { Int($0) }.map { Reaction(emoji(named: String(match.1)), $0) }
        }
    }

    /// `3 replies`
    private static func replies(_ text: String?) -> Int? {
        text?.firstMatch(of: /(\d{1,5}) (?:repl|respost)/.ignoresCase()).flatMap { Int($0.1) }
    }

    // MARK: Emoji

    static func emoji(named name: String) -> String {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard name.allSatisfy(\.isASCII) else { return String(name.prefix(4)) }
        let plain = name.lowercased().split(separator: ":").first.map(String.init) ?? name
        return emojis[plain] ?? ":\(String(name.prefix(24))):"
    }

    /// The names most used in chats, and those of GitHub's reactions.
    private static let emojis: [String: String] = [
        "+1": "👍", "thumbsup": "👍", "-1": "👎", "thumbsdown": "👎", "heart": "❤️", "tada": "🎉", "hooray": "🎉", "rocket": "🚀",
        "eyes": "👀", "white_check_mark": "✅", "heavy_check_mark": "✔️", "ballot_box_with_check": "☑️", "x": "❌", "warning": "⚠️",
        "fire": "🔥", "raised_hands": "🙌", "clap": "👏", "pray": "🙏", "wave": "👋", "muscle": "💪", "ok_hand": "👌", "100": "💯",
        "joy": "😂", "laugh": "😄", "laughing": "😆", "smile": "😄", "slightly_smiling_face": "🙂", "blush": "😊", "wink": "😉",
        "sweat_smile": "😅", "thinking_face": "🤔", "thinking": "🤔", "confused": "😕", "cry": "😢", "sob": "😭", "heart_eyes": "😍",
        "sunglasses": "😎", "partying_face": "🥳", "exploding_head": "🤯", "facepalm": "🤦", "shrug": "🤷", "saluting_face": "🫡",
        "melting_face": "🫠", "sparkles": "✨", "star": "⭐", "zap": "⚡", "bulb": "💡", "memo": "📝", "pushpin": "📌", "calendar": "📅",
        "chart_with_upwards_trend": "📈", "bug": "🐛", "ship": "🚢", "coffee": "☕", "beers": "🍻", "pizza": "🍕", "point_up": "☝️",
        "point_right": "👉", "point_down": "👇", "red_circle": "🔴", "large_green_circle": "🟢", "large_yellow_circle": "🟡",
        "purple_heart": "💜", "blue_heart": "💙", "green_heart": "💚", "question": "❓", "exclamation": "❗", "hourglass": "⌛",
    ]
}

extension JSONValue {
    func intValue(of keys: String...) -> Int? { find(keys)?.intValue }
}
