import Foundation
import NocthlyCore

/// Text and grouping rules of the widgets, without views.
nonisolated struct WidgetFormat {
    struct Day: Identifiable, Equatable {
        var id: Date
        var title: String
        var events: [CalendarEvent]
    }

    var locale: Locale
    var calendar: Calendar
    var now: Date

    init(locale: Locale = AppLanguage.current.locale, calendar: Calendar = .current, now: Date = Date()) {
        self.locale = locale
        self.calendar = calendar
        self.now = now
    }

    /// Events by day, in order; all-day events first.
    func days(_ events: [CalendarEvent]) -> [Day] {
        Dictionary(grouping: events) { calendar.startOfDay(for: $0.start) }
            .map { day, events in
                Day(id: day, title: title(ofDay: day), events: events.sorted {
                    ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title)
                })
            }
            .sorted { $0.id < $1.id }
    }

    func title(ofDay day: Date) -> String {
        switch calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day {
        case 0: L("Hoje", "Today")
        case 1: L("Amanhã", "Tomorrow")
        case -1: L("Ontem", "Yesterday")
        default: day.formatted(style().weekday(.wide).day().month(.wide))
        }
    }

    func time(of event: CalendarEvent) -> String {
        if event.isAllDay { return L("Dia inteiro", "All day") }
        let start = event.start.formatted(style().hour().minute())
        guard event.end > event.start else { return start }
        return "\(start) – \(event.end.formatted(style().hour().minute()))"
    }

    /// From ten minutes before the start until the end.
    func isJoinable(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && event.start.addingTimeInterval(-600) <= now && now < event.end
    }

    /// "Ana, Bruno +3"
    static func people(_ names: [String], limit: Int = 2) -> String {
        let shown = names.prefix(limit).joined(separator: ", ")
        return names.count > limit ? "\(shown) +\(names.count - limit)" : shown
    }

    /// Up to two letters: the first and the last name.
    static func initials(of name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first?.first else { return "?" }
        guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }

    /// Cells of a table result as a table to draw. Columns that hold only numbers line up on the right.
    static func table(columns: [String], rows: [[String]]) -> MarkdownTable {
        let count = max(columns.count, rows.map(\.count).max() ?? 0)
        func cells(_ values: [String]) -> [MarkdownText] {
            (0..<count).map { plain($0 < values.count ? values[$0] : "") }
        }
        let alignments = (0..<count).map { column -> MarkdownTable.Alignment in
            let values = rows.compactMap { column < $0.count && !$0[column].isEmpty ? $0[column] : nil }
            return !values.isEmpty && values.allSatisfy(isNumber) ? .trailing : .leading
        }
        return MarkdownTable(alignments: alignments, header: cells(columns), rows: rows.map(cells))
    }

    /// Text without Markdown, where only web addresses are links.
    static func plain(_ text: String) -> MarkdownText {
        MarkdownText(runs: LinkPolicy.split(text).map { MarkdownRun(text: $0.text, link: $0.link) })
    }

    static func isNumber(_ text: String) -> Bool {
        text.contains(where: \.isNumber) && text.allSatisfy { $0.isNumber || " .,-+%$€£R/:".contains($0) }
    }

    private func style() -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
