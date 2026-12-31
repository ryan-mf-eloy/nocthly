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

    /// A mark on the line of time: "14h", "2 PM".
    func hour(_ date: Date) -> String {
        let hour = date.formatted(style().hour())
        return hour.allSatisfy(\.isNumber) ? "\(Int(hour) ?? 0)h" : hour
    }

    func clock(_ date: Date) -> String { date.formatted(style().hour().minute()) }

    /// "15:30 às 16:30", "3:30 – 4:30 PM".
    func hours(from start: Date, to end: Date) -> String {
        guard end > start else { return clock(start) }
        return locale.language.languageCode == .portuguese
            ? "\(clock(start)) às \(clock(end))"
            : (start..<end).formatted(intervalStyle.hour().minute())
    }

    /// "45 min", "1 h", "1 h 30".
    func length(from start: Date, to end: Date) -> String {
        let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60)"
    }

    /// "quinta, 31"
    func heading(ofDay day: Date) -> String {
        let weekday = day.formatted(style().weekday(.wide)).replacingOccurrences(of: "-feira", with: "")
        let isThisMonth = calendar.isDate(day, equalTo: now, toGranularity: .month)
            || abs(calendar.dateComponents([.day], from: now, to: day).day ?? 99) < 7
        return isThisMonth
            ? "\(weekday), \(calendar.component(.day, from: day))"
            : "\(weekday), \(short(day))"
    }

    /// With whatever it takes to be sure of the day: "sexta, 23 de janeiro", "sexta, 22 de janeiro de 2027".
    func wholeDay(_ day: Date) -> String {
        var style = style().weekday(.wide).day().month(.wide)
        if !calendar.isDate(day, equalTo: now, toGranularity: .year) { style = style.year() }
        return day.formatted(style).replacingOccurrences(of: "-feira", with: "")
    }

    /// "qui", "Thu".
    func weekday(_ day: Date) -> String {
        day.formatted(style().weekday(.abbreviated)).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// How long ago, in the fewest words: "hoje", "ontem", "seg", "21 jan".
    func ago(_ date: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return L("hoje", "today")
        case 1: return L("ontem", "yesterday")
        case -1: return L("amanhã", "tomorrow")
        case 2..<7: return weekday(date)
        default: return short(date)
        }
    }

    /// "21 jan", "21 jan 2025"
    private func short(_ day: Date) -> String {
        let style = style().day().month(.abbreviated)
        return day.formatted(calendar.isDate(day, equalTo: now, toGranularity: .year) ? style : style.year())
            .replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " de ", with: " ")
    }

    /// The hour today, otherwise the day.
    func moment(_ date: Date) -> String { calendar.isDate(date, inSameDayAs: now) ? clock(date) : ago(date) }

    /// "0:08", "3:12", "1:02:40"
    static func time(ofSeconds seconds: Double) -> String {
        let total = seconds.isFinite ? max(Int(min(seconds, 360_000).rounded()), 0) : 0
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        return total >= 3600
            ? "\(total / 3600):\(two(total / 60 % 60)):\(two(total % 60))"
            : "\(total / 60):\(two(total % 60))"
    }

    /// "Ana, Bruno +3"
    static func people(_ names: [String], limit: Int = 2) -> String {
        let shown = names.prefix(limit).joined(separator: ", ")
        return names.count > limit ? "\(shown) +\(names.count - limit)" : shown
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

    private var intervalStyle: Date.IntervalFormatStyle {
        Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    private func style() -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
