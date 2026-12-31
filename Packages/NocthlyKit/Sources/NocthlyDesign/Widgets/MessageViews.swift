import NocthlyCore
import SwiftUI

/// A conversation as it looks in the chat: people, what they said, and how the others took it.
struct MessageList: View {
    let rows: [WidgetModel.Row]
    let serviceID: String?
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow
    @State private var isExpanded = false
    private let limit = 6

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        let isLong = rows.count > limit + 1
        let visible = isLong && !isExpanded ? Array(rows.prefix(limit)) : rows
        let people = rows.map(\.title)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MessageGroup.groups(of: visible).enumerated()), id: \.offset) { index, group in
                MessageGroupView(group: group, people: people, isSquare: serviceID == "slack", format: format, onOpen: onOpen)
                    .staggeredAppear(index: index)
                    .transition(.opacity)
            }
            if isLong { MoreButton(rest: rows.count - limit, isExpanded: $isExpanded) }
        }
        .nAnimation(.route, value: isExpanded)
    }
}

/// What one person said without being interrupted.
nonisolated struct MessageGroup: Equatable {
    var author: String
    var messages: [WidgetModel.Row]

    static func groups(of rows: [WidgetModel.Row]) -> [MessageGroup] {
        rows.reduce(into: []) { groups, row in
            if let last = groups.last, last.author == row.title, follows(row, last.messages.last) {
                groups[groups.count - 1].messages.append(row)
            } else {
                groups.append(MessageGroup(author: row.title, messages: [row]))
            }
        }
    }

    /// After a while, or in another channel, the same person starts again.
    private static func follows(_ row: WidgetModel.Row, _ previous: WidgetModel.Row?) -> Bool {
        guard let previous, previous.message?.channel == row.message?.channel else { return false }
        guard let date = row.date, let before = previous.date else { return true }
        return abs(date.timeIntervalSince(before)) < 600
    }
}

private struct MessageGroupView: View {
    let group: MessageGroup
    let people: [String]
    let isSquare: Bool
    let format: WidgetFormat
    let onOpen: (URL) -> Void

    var body: some View {
        let first = group.messages[0]
        HStack(alignment: .top, spacing: 10) {
            PersonMark(name: group.author, imageURL: first.imageURL, needsClick: first.imageNeedsClick, side: 24, isSquare: isSquare)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(group.author).nText(.label, NTheme.textPrimary).lineLimit(1)
                    if let time = first.date.map(format.moment) ?? first.trailing {
                        Text(time).nText(.caption, NTheme.textTertiary).monospacedDigit().lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                ForEach(Array(group.messages.enumerated()), id: \.offset) { _, row in
                    MessageText(row: row, people: people, onOpen: onOpen)
                }
            }
        }
    }
}

private struct MessageText: View {
    let row: WidgetModel.Row
    let people: [String]
    let onOpen: (URL) -> Void
    @State private var isHovered = false
    @Environment(\.widgetDesk) private var desk
    @Environment(\.nWidgetSource) private var source

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let text = row.subtitle, !text.isEmpty {
                Text(ChatText.attributed(text, people: people))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .suppressesSystemMenu()
            }
            if let message = row.message, !message.reactions.isEmpty || (message.replies ?? 0) > 0 {
                HStack(spacing: 6) {
                    ForEach(Array(message.reactions.prefix(6).enumerated()), id: \.offset) { _, reaction in
                        ReactionPill(reaction: reaction)
                    }
                    if let replies = message.replies, replies > 0 {
                        Text(replies == 1 ? L("1 resposta", "1 reply") : L("\(replies) respostas", "\(replies) replies"))
                            .nText(.caption, NTheme.textSecondary)
                            .padding(.leading, message.reactions.isEmpty ? 0 : 4)
                    }
                }
                .padding(.bottom, 2)
            }
            // Buttons under every message would be more than the messages: the way in is under the pointer.
            if let place, desk?.drafts[place] != nil || desk?.lastDeed(at: place, since: source.date) != nil {
                ActionPanel(row: row, onOpen: onOpen).padding(.vertical, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if let reply {
                    NIconButton(WidgetActionText.symbol(reply.kind), label: label(reply)) { open(reply) }.keyboardZone(reply.startsWriting)
                }
                if let url = row.url, LinkPolicy.allows(url) {
                    NIconButton("arrow.up.right", label: L("Abrir mensagem", "Open message")) { onOpen(url) }
                }
            }
            .background(NTheme.panel, in: Capsule())
            .opacity(isHovered ? 1 : 0)
            .offset(y: -8)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        // Without a pointer there is no other way to it.
        .accessibilityActions { if let reply { Button(label(reply)) { open(reply) } } }
        .animation(NMotion.hover, value: isHovered)
        .nAnimation(.route, value: place.flatMap { desk?.drafts[$0]?.action.id })
    }

    private var place: WidgetDesk.Place? { row.thing.map(source.place) }

    /// Until it was opened or done, which then shows below.
    private var reply: WidgetAction? {
        guard let desk, let place, desk.drafts[place] == nil, desk.lastDeed(at: place, since: source.date) == nil else { return nil }
        return desk.actions(row.openActions).first
    }

    private func label(_ action: WidgetAction) -> String { WidgetActionText.label(action.kind, serviceID: source.serviceID) }

    private func open(_ action: WidgetAction) {
        if let place { desk?.open(action, at: place, title: row.title, serviceID: source.serviceID) }
    }
}

private struct ReactionPill: View {
    let reaction: WidgetModel.Message.Reaction

    var body: some View {
        HStack(spacing: 5) {
            Text(reaction.emoji).font(NTheme.Fonts.symbol(12)).lineLimit(1)
            Text(verbatim: "\(reaction.count)").nText(.caption, NTheme.textPrimary.opacity(0.8)).monospacedDigit()
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(NTheme.surface, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// The marks that people type in a chat: `*bold*`, `code`, @someone, #somewhere and addresses.
nonisolated enum ChatText {
    struct Piece: Equatable {
        enum Look: Equatable { case plain, bold, code, mention }
        var text: String
        var look: Look = .plain
        var link: URL?
    }

    static func pieces(_ text: String) -> [Piece] {
        LinkPolicy.split(text).flatMap { part -> [Piece] in
            if let link = part.link { return [Piece(text: part.text, link: link)] }
            return marked(part.text[...])
        }
    }

    /// The earliest mark, then whatever is left. Marks only count around whole words.
    private static func marked(_ text: Substring) -> [Piece] {
        var pieces: [Piece] = []
        var rest = text
        while let match = rest.firstMatch(
            of: /(?<before>^|[\s(\["'])(?:`(?<code>[^`\n]+)`|\*(?<bold>[^\s*](?:[^*\n]*[^\s*])?)\*(?![\w*])|(?<mention>[@#][\p{L}\p{N}][\p{L}\p{N}._-]*[\p{L}\p{N}]|[@#][\p{L}]))/
        ) {
            let before = rest[..<match.range.lowerBound] + match.output.before
            if !before.isEmpty { pieces.append(Piece(text: String(before))) }
            if let code = match.output.code {
                pieces.append(Piece(text: String(code), look: .code))
            } else if let bold = match.output.bold {
                pieces.append(Piece(text: String(bold), look: .bold))
            } else if let mention = match.output.mention {
                pieces.append(Piece(text: String(mention), look: .mention))
            }
            rest = rest[match.range.upperBound...]
        }
        if !rest.isEmpty { pieces.append(Piece(text: String(rest))) }
        return pieces
    }

    /// Whoever is mentioned has the colour of their picture beside the messages.
    static func color(ofMention mention: String, people: [String]) -> NColorValue {
        guard mention.hasPrefix("@") else { return NTheme.Palette.textPrimary }
        let name = mention.dropFirst().lowercased()
        let person = people.first { person in
            let person = person.lowercased()
            return person == name || person.split(separator: " ").first.map(String.init) == name
        }
        return ServiceStyle.color(for: person ?? String(mention.dropFirst()))
    }

    @MainActor
    static func attributed(_ text: String, people: [String]) -> AttributedString {
        pieces(text).reduce(into: AttributedString()) { result, piece in
            let run = MarkdownRun(text: piece.text, style: piece.look == .bold ? .bold : piece.look == .code ? .code : [], link: piece.link)
            var part = MarkdownStyle.attributed(MarkdownText(runs: [run]), .body)
            if piece.look == .mention {
                part[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = NTypeface.font(NTextStyle.body.size, .medium)
                part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = color(ofMention: piece.text, people: people).color
            } else if piece.link == nil {
                part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = NTheme.textPrimary.opacity(0.87)
            }
            result += part
        }
    }
}
