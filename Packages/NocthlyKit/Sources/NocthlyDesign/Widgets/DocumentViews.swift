import NocthlyCore
import SwiftUI

/// Pages, notes and files: what it is, where it lives, when it changed.
struct PageRow: View {
    let row: WidgetModel.Row
    let page: WidgetModel.Page
    let serviceID: String?
    let format: WidgetFormat

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            PageMark(page: page, serviceID: serviceID, side: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).nText(.label, NTheme.textPrimary).lineLimit(1)
                if let support = page.place ?? row.subtitle, !support.isEmpty {
                    Text(support).nText(.caption, NTheme.textTertiary).lineLimit(1)
                }
            }
            Spacer(minLength: NTheme.Space.s)
            if let when = row.date.map(format.ago) ?? row.trailing {
                Text(when).nText(.caption, NTheme.textTertiary).fixedSize()
            }
        }
    }

    static func spoken(_ row: WidgetModel.Row, _ page: WidgetModel.Page, _ format: WidgetFormat) -> String {
        [row.title, FileMark.name(of: page.kind), page.place ?? row.subtitle, row.date.map(format.ago) ?? row.trailing]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// The picture that the author gave to a page, or what kind of file it is.
struct PageMark: View {
    let page: WidgetModel.Page
    let serviceID: String?
    let side: CGFloat

    var body: some View {
        Group {
            if let emoji = page.emoji {
                Text(emoji).font(NTheme.Fonts.symbol(side * 0.9)).lineLimit(1).fixedSize()
            } else {
                FileMark(kind: page.kind, serviceID: serviceID, side: side)
            }
        }
        .frame(width: side + 4, height: side + 4)
        .accessibilityHidden(true)
    }
}

/// A kind of file in the colour people know it by.
struct FileMark: View {
    typealias Kind = WidgetModel.Page.Kind
    let kind: Kind
    let serviceID: String?
    let side: CGFloat

    var body: some View {
        Group {
            if serviceID == "google-drive", kind == .sheet || kind == .text {
                ServiceIcon(id: kind == .text ? "google-docs" : "google-sheets", name: Self.name(of: kind) ?? "", size: side)
            } else {
                let look = Self.look(of: kind)
                Image(systemName: look.symbol).font(NTheme.Fonts.symbol(side * 0.82)).foregroundStyle(look.color)
            }
        }
        .frame(minWidth: side, minHeight: side)
        .accessibilityHidden(true)
    }

    private static func look(of kind: Kind) -> (symbol: String, color: Color) {
        func color(_ hex: String) -> Color { Color(hex: hex) ?? NTheme.textSecondary }
        return switch kind {
        case .page: ("doc.text", NTheme.textSecondary)
        case .database: ("tablecells", NTheme.textSecondary)
        case .folder: ("folder.fill", color("#8AB4F8"))
        case .text: ("doc.text.fill", color("#5AA2FF"))
        case .sheet: ("tablecells.fill", color("#34D399"))
        case .slides: ("rectangle.on.rectangle.angled.fill", color("#FBBF24"))
        case .pdf: ("doc.richtext.fill", color("#FF7373"))
        case .image: ("photo.fill", color("#C58AF9"))
        case .video: ("film.fill", color("#F28FB1"))
        case .audio: ("waveform", color("#F2A65A"))
        case .archive: ("doc.zipper", NTheme.textSecondary)
        case .code: ("chevron.left.forwardslash.chevron.right", NTheme.textSecondary)
        case .other: ("doc.fill", NTheme.textSecondary)
        }
    }

    static func name(of kind: Kind) -> String? {
        switch kind {
        case .page, .other: nil
        case .database: L("tabela", "database")
        case .folder: L("pasta", "folder")
        case .text: L("documento", "document")
        case .sheet: L("planilha", "spreadsheet")
        case .slides: L("apresentação", "slides")
        case .pdf: "PDF"
        case .image: L("imagem", "image")
        case .video: L("vídeo", "video")
        case .audio: L("áudio", "audio")
        case .archive: L("arquivo compactado", "archive")
        case .code: L("código", "code")
        }
    }

    static func kind(ofFile name: String) -> Kind { Kind(fileName: name) }
}

/// A page to read: its picture and name, where it lives, and the text.
struct PageReader: View {
    let row: WidgetModel.Row
    let support: String?
    let serviceID: String?
    let markdown: String
    let onOpen: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: NTheme.Space.s) {
                if let emoji = row.page?.emoji { Text(emoji).font(NTheme.Fonts.symbol(17)).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let support, !support.isEmpty { Text(support).nText(.caption, NTheme.textTertiary).lineLimit(1) }
                }
            }
            ActionPanel(row: row, onOpen: onOpen)
            if !text.allSatisfy(\.isWhitespace) {
                Collapsible(limit: 220) { MarkdownView(text, onOpen: onOpen) }
            }
        }
        .staggeredAppear(index: 0)
    }

    /// Pages often begin with their own title again.
    private var text: String { Self.withoutTitle(markdown, row.title) }

    nonisolated static func withoutTitle(_ markdown: String, _ title: String) -> String {
        let text = markdown.drop(while: \.isWhitespace)
        guard text.hasPrefix("# ") else { return markdown }
        let line = text.prefix { !$0.isNewline }
        guard line.dropFirst(2).trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(title) == .orderedSame else { return markdown }
        return String(text.dropFirst(line.count).drop(while: \.isWhitespace))
    }
}

// MARK: - Meetings

struct MeetingRow: View {
    let row: WidgetModel.Row
    let meeting: WidgetModel.Meeting
    let format: WidgetFormat
    /// When every row has one, the times form a column at the left, as wide as the longest.
    let timeWidth: CGFloat?

    var body: some View {
        HStack(spacing: NTheme.Space.m) {
            if let timeWidth {
                Text(Self.when(row, format) ?? "").nText(.caption, NTheme.textTertiary).monospacedDigit().lineLimit(1)
                    .frame(width: timeWidth, alignment: .leading)
            }
            Text(row.title).nText(.body, NTheme.textPrimary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if !meeting.people.isEmpty { NAvatarStack(meeting.people, side: 20, limit: 3).accessibilityHidden(true) }
            if let outcome {
                Text(outcome).nText(.caption, NTheme.textTertiary).fixedSize().frame(minWidth: 60, alignment: .trailing)
            }
        }
    }

    private static func when(_ row: WidgetModel.Row, _ format: WidgetFormat) -> String? { row.date.map(format.moment) ?? row.trailing }

    /// About the width of the longest time, or nil when one is missing: "ontem" needs half of what "yesterday" does.
    static func timeWidth(_ rows: [WidgetModel.Row], _ format: WidgetFormat) -> CGFloat? {
        let times = rows.compactMap { when($0, format) }
        guard times.count == rows.count, let longest = times.map(\.count).max() else { return nil }
        return min(max(CGFloat(longest) * 6.2, 36), 78)
    }

    /// The most useful of what is known.
    private var outcome: String? {
        if let tasks = meeting.tasks, tasks > 0 { return MeetingWords.tasks(tasks) }
        if let decisions = meeting.decisions, decisions > 0 { return MeetingWords.decisions(decisions) }
        return meeting.minutes.map { "\($0) min" }
    }

    static func spoken(_ row: WidgetModel.Row, _ meeting: WidgetModel.Meeting, _ format: WidgetFormat) -> String {
        var parts = [row.title]
        if let when = when(row, format) { parts.append(when) }
        if !meeting.people.isEmpty { parts.append(L("com ", "with ") + WidgetFormat.people(meeting.people, limit: 4)) }
        if let decisions = meeting.decisions, decisions > 0 { parts.append(MeetingWords.decisions(decisions)) }
        if let tasks = meeting.tasks, tasks > 0 { parts.append(MeetingWords.tasks(tasks)) }
        return parts.joined(separator: ", ")
    }
}

private enum MeetingWords {
    static func tasks(_ count: Int) -> String { count == 1 ? L("1 tarefa", "1 task") : L("\(count) tarefas", "\(count) tasks") }
    static func decisions(_ count: Int) -> String {
        count == 1 ? L("1 decisão", "1 decision") : L("\(count) decisões", "\(count) decisions")
    }
}

/// One meeting: when and with whom, what came out of it, and the summary folded.
struct MeetingPage: View {
    let row: WidgetModel.Row
    let meeting: WidgetModel.Meeting
    let markdown: String
    let onOpen: (URL) -> Void
    @Environment(\.nFixedNow) private var fixedNow

    var body: some View {
        let format = WidgetFormat(now: fixedNow ?? Date())
        VStack(alignment: .leading, spacing: NTheme.Space.m) {
            HStack(alignment: .top, spacing: NTheme.Space.m) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).nText(.heading, NTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let when = when(format) { Text(when).nText(.caption, NTheme.textTertiary).monospacedDigit() }
                }
                Spacer(minLength: 0)
                if !meeting.people.isEmpty { NAvatarStack(meeting.people, side: 22, limit: 5) }
            }
            if (meeting.decisions ?? 0) + (meeting.tasks ?? 0) > 0 {
                HStack(spacing: NTheme.Space.l) {
                    if let decisions = meeting.decisions, decisions > 0 {
                        Fact(MeetingWords.decisions(decisions)) { FactSymbol("arrow.triangle.branch") }
                    }
                    if let tasks = meeting.tasks, tasks > 0 { Fact(MeetingWords.tasks(tasks)) { FactSymbol("circle") } }
                }
            }
            if !markdown.allSatisfy(\.isWhitespace) {
                Collapsible(limit: 130) { MarkdownView(PageReader.withoutTitle(markdown, row.title), onOpen: onOpen) }
            }
        }
        .staggeredAppear(index: 0)
    }

    private func when(_ format: WidgetFormat) -> String? {
        let day = row.date.map { "\(format.title(ofDay: format.calendar.startOfDay(for: $0))), \(format.clock($0))" } ?? row.trailing
        let parts = [day, meeting.minutes.map { "\($0) min" }].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
