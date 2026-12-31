import NocthlyCore
import SwiftUI

/// Mail in a list: who, about what, and the first words. What was not read yet is brighter.
struct MailList: View {
    let rows: [WidgetModel.Row]
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        GrowingList(rows) { row, _, _ in
            if let mail = row.mail {
                ActionRow(row: row, label: spoken(row, mail, format), alignment: .top, padding: 8, inset: MailRow.textStart, onOpen: onOpen) {
                    MailRow(row: row, mail: mail, format: format)
                }
            }
        }
    }

    private func spoken(_ row: WidgetModel.Row, _ mail: WidgetModel.Mail, _ format: WidgetFormat) -> String {
        var parts = [mail.sender, row.title]
        if mail.isUnread { parts.insert(L("não lida", "unread"), at: 0) }
        if let text = mail.text { parts.append(String(text.prefix(160))) }
        if !mail.attachments.isEmpty { parts.append(L("\(mail.attachments.count) anexos", "\(mail.attachments.count) attachments")) }
        if let time = row.date.map(format.moment) ?? row.trailing { parts.append(time) }
        return parts.joined(separator: ", ")
    }
}

private struct MailRow: View {
    let row: WidgetModel.Row
    let mail: WidgetModel.Mail
    let format: WidgetFormat
    private static let side: CGFloat = 28
    static let textStart = side + NTheme.Space.m

    var body: some View {
        HStack(alignment: .top, spacing: NTheme.Space.m) {
            PersonMark(name: mail.sender, imageURL: row.imageURL, needsClick: row.imageNeedsClick, side: Self.side).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(mail.sender).nText(.label, mail.isUnread ? NTheme.textPrimary : NTheme.textSecondary).lineLimit(1)
                    if mail.isUnread { Circle().fill(Color(hex: "#5AA2FF") ?? NTheme.accent).frame(width: 6, height: 6) }
                    Spacer(minLength: NTheme.Space.s)
                    if !mail.attachments.isEmpty {
                        Image(systemName: "paperclip").font(NTheme.Fonts.symbol(10.5)).foregroundStyle(NTheme.textTertiary)
                    }
                    if let time = row.date.map(format.moment) ?? row.trailing {
                        Text(time).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize()
                    }
                }
                Text(row.title).nText(.body, NTheme.textPrimary.opacity(mail.isUnread ? 1 : 0.8)).lineLimit(1)
                if let text = mail.text, !text.isEmpty {
                    Text(text).nText(.caption, NTheme.textTertiary).lineLimit(1)
                }
            }
        }
    }
}

/// One message, or a conversation of them: the last one open, the others folded to a line.
struct MailPage: View {
    let subject: String
    let rows: [WidgetModel.Row]
    /// The whole conversation, which is what can be answered or put away.
    let about: WidgetModel.Row?
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow
    @State private var open: Set<Int>

    init(subject: String, rows: [WidgetModel.Row], about: WidgetModel.Row?, onOpen: @escaping (URL) -> Void) {
        self.subject = subject
        self.rows = rows
        self.about = about
        self.onOpen = onOpen
        _open = State(initialValue: [rows.count - 1])
    }

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            Text(subject)
                .nText(.heading, NTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let about { ActionPanel(row: about, onOpen: onOpen) }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if let mail = row.mail {
                    MailMessage(
                        row: row, mail: mail, isOpen: open.contains(index), canFold: rows.count > 1, format: format, onOpen: onOpen
                    ) {
                        open.formSymmetricDifference([index])
                    }
                    .staggeredAppear(index: index)
                    if index < rows.count - 1 { NDivider() }
                }
            }
        }
        .nAnimation(.route, value: open)
    }
}

private struct MailMessage: View {
    let row: WidgetModel.Row
    let mail: WidgetModel.Mail
    let isOpen: Bool
    let canFold: Bool
    let format: WidgetFormat
    let onOpen: (URL) -> Void
    let onToggle: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if canFold {
                StatefulButton(action: onToggle) { head } surface: { label, state in
                    label
                        .contentShape(Rectangle())
                        .opacity(state.isPressed ? 0.7 : 1)
                        .focusRing(state.isFocused, in: RoundedRectangle(cornerRadius: NTheme.Radius.small, style: .continuous))
                }
                .accessibilityHint(isOpen ? L("Recolhe", "Folds it") : L("Abre", "Opens it"))
            } else {
                head
            }
            if isOpen, let text = mail.text, !text.isEmpty {
                Collapsible(limit: 220) {
                    // Mail is plain text: a line that starts with # or - is not a heading or a list.
                    Text(MarkdownStyle.attributed(WidgetFormat.plain(text), .reading))
                        .foregroundStyle(NTheme.textPrimary.opacity(0.9))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .suppressesSystemMenu()
                }
                .transition(.opacity)
            }
            if isOpen, !mail.attachments.isEmpty {
                Wrap(spacing: NTheme.Space.l) {
                    ForEach(Array(mail.attachments.prefix(8).enumerated()), id: \.offset) { _, name in
                        Fact(name) { FileMark(kind: FileMark.kind(ofFile: name), serviceID: nil, side: 14) }
                    }
                }
            }
        }
    }

    private var head: some View {
        HStack(spacing: 10) {
            PersonMark(name: mail.sender, imageURL: row.imageURL, needsClick: row.imageNeedsClick, side: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(mail.sender).nText(.label, NTheme.textPrimary).lineLimit(1)
                if let support { Text(support).nText(.caption, NTheme.textTertiary).lineLimit(1) }
            }
            Spacer(minLength: NTheme.Space.s)
            if let time = row.date.map(format.moment) ?? row.trailing {
                Text(time).nText(.caption, NTheme.textTertiary).monospacedDigit().fixedSize()
            }
        }
        .frame(minHeight: NTheme.minimumTarget)
        .accessibilityElement(children: .combine)
    }

    private var support: String? {
        if !isOpen { return mail.text.map { String($0.prefix(200)).split(whereSeparator: \.isWhitespace).joined(separator: " ") } }
        return mail.recipients.isEmpty ? nil : L("para \(WidgetFormat.people(mail.recipients))", "to \(WidgetFormat.people(mail.recipients))")
    }
}
