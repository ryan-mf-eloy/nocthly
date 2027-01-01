import Foundation
import NocthlyCore

/// Times, durations and one-line texts of the meetings screen.
nonisolated enum MeetingText {
    // MARK: Inside a meeting

    /// "12:34", or "1:02:34" from the first hour on. The same shape the answers cite.
    static func stamp(_ time: TimeInterval) -> String {
        let total = time.isFinite ? max(0, Int(time)) : 0
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(padded(minutes)):\(padded(seconds))" : "\(padded(minutes)):\(padded(seconds))"
    }

    /// Reads "12:34" and "1:02:34". `nil` for anything else.
    static func seconds(from stamp: some StringProtocol) -> TimeInterval? {
        let parts = stamp.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (2...3).contains(parts.count), let last = parts.last, let seconds = last, seconds < 60 else { return nil }
        var total = 0
        for part in parts {
            guard let part, part >= 0, part < 1000 else { return nil }
            total = total * 60 + part
        }
        return TimeInterval(total)
    }

    /// Somebody called the person and there is nothing to suggest.
    static var noAnswer: String { L("Sem sugestão a tempo.", "No suggestion in time.") }

    // MARK: About a meeting

    /// "52 min", "1 h" or "1 h 05". Never less than a minute.
    static func duration(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int((interval.isFinite ? interval : 0) / 60 + 0.5))
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest < 10 ? "0" : "")\(rest)"
    }

    static func duration(of meeting: Meeting) -> String? {
        meeting.endedAt.map { duration($0.timeIntervalSince(meeting.startedAt)) }
    }

    static func title(of meeting: Meeting) -> String {
        let title = meeting.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? L("Reunião sem título", "Untitled meeting") : title
    }

    // MARK: Clock

    /// "10:42" or "10:42 AM".
    static func time(_ date: Date, clock: MeetingsClock) -> String {
        date.formatted(style(clock, time: .shortened))
    }

    /// "10:42" and "AM", or nothing where the day has 24 hours.
    static func timeParts(_ date: Date, clock: MeetingsClock) -> (digits: String, period: String) {
        let text = time(date, clock: clock)
        let digits = text.prefix { $0.isNumber || $0 == ":" }
        return (String(digits), text.dropFirst(digits.count).trimmingCharacters(in: .whitespaces))
    }

    /// "Ontem, 9:42 · 52 min".
    static func moment(of meeting: Meeting, clock: MeetingsClock) -> String {
        ["\(day(meeting.startedAt, clock: clock)), \(time(meeting.startedAt, clock: clock))", duration(of: meeting)]
            .compactMap(\.self).joined(separator: " · ")
    }

    /// When a meeting was, as short as it can be told: "10:00", "ontem", "seg", "7 jan".
    static func when(_ date: Date, clock: MeetingsClock) -> String {
        let days = distance(to: date, clock: clock)
        switch days {
        case 0: return time(date, clock: clock)
        case -1: return L("ontem", "yesterday")
        case -6 ... -2: return date.formatted(style(clock).weekday(.abbreviated)).replacing(".", with: "")
        default: return date.formatted(style(clock).day().month(.abbreviated)).replacing(".", with: "").replacing(" de ", with: " ")
        }
    }

    /// "Janeiro", with the year when it is another one.
    static func month(_ date: Date, clock: MeetingsClock) -> String {
        let isSameYear = clock.calendar.isDate(date, equalTo: clock.now(), toGranularity: .year)
        let base = style(clock).month(.wide)
        let text = date.formatted(isSameYear ? base : base.year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// How long until something starts: "em 12 min", "em 2 h 15", "amanhã". `nil` once it is over.
    static func wait(for event: CalendarEvent, clock: MeetingsClock) -> String? {
        let now = clock.now()
        guard event.end > now else { return nil }
        if event.start <= now { return L("agora", "now") }
        if distance(to: event.start, clock: clock) == 1 { return L("amanhã", "tomorrow") }
        let minutes = max(1, Int((event.start.timeIntervalSince(now) / 60).rounded(.up)))
        let length = duration(TimeInterval(minutes * 60))
        return L("em \(length)", "in \(length)")
    }

    private static func distance(to date: Date, clock: MeetingsClock) -> Int {
        let calendar = clock.calendar
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: clock.now()), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "Hoje", "Ontem", "Quinta-feira, 14 de janeiro", with the year when it is another one.
    static func day(_ date: Date, clock: MeetingsClock) -> String {
        let now = clock.now(), calendar = clock.calendar
        switch distance(to: date, clock: clock) {
        case 0: return L("Hoje", "Today")
        case -1: return L("Ontem", "Yesterday")
        case 1: return L("Amanhã", "Tomorrow")
        default: break
        }
        let base = style(clock).day().month(.wide)
        let isSameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let text = date.formatted(isSameYear ? base.weekday(.wide) : base.year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// What is in sight: a day, "2 a 8 de março" or "Março", with the year when it is another one.
    static func span(_ span: AgendaSpan, clock: MeetingsClock) -> String {
        switch span.view {
        case .upcoming, .day: return day(span.anchor, clock: clock)
        case .month: return month(span.anchor, clock: clock)
        case .week:
            guard let last = span.days.last else { return "" }
            let calendar = clock.calendar, now = clock.now()
            let isSameYear = calendar.isDate(span.start, equalTo: now, toGranularity: .year) && calendar.isDate(last, equalTo: now, toGranularity: .year)
            let base = Date.IntervalFormatStyle(locale: AppLanguage.current.locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
            return (span.start..<last).formatted(isSameYear ? base : base.year()).replacing(".", with: "")
        }
    }

    /// "seg", as it stands over a column.
    static func weekday(_ date: Date, clock: MeetingsClock) -> String {
        date.formatted(style(clock).weekday(.abbreviated)).replacing(".", with: "")
    }

    /// "14:00", or "2 PM" where that is enough.
    static func hour(_ hour: Int, clock: MeetingsClock) -> String {
        guard let date = clock.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: clock.now()) else { return "" }
        return date.formatted(style(clock).hour())
    }

    /// "qua, 4 mar · 10:00 a 10:45".
    static func moment(of item: AgendaItem, clock: MeetingsClock) -> String {
        let calendar = clock.calendar
        // The end of a whole day is the start of the next one.
        let last = item.isAllDay ? max(item.end.addingTimeInterval(-1), item.start) : item.end
        let first = day(item.start, clock: clock)
        if item.isAllDay {
            return calendar.isDate(item.start, inSameDayAs: last) ? first : L("\(first) a \(day(last, clock: clock))", "\(first) to \(day(last, clock: clock))")
        }
        return "\(first) · " + L("\(time(item.start, clock: clock)) a \(time(last, clock: clock))", "\(time(item.start, clock: clock)) to \(time(last, clock: clock))")
    }

    private static func style(_ clock: MeetingsClock, time: Date.FormatStyle.TimeStyle? = nil) -> Date.FormatStyle {
        let locale = AppLanguage.current.locale, calendar = clock.calendar
        guard let time else { return Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }
        return Date.FormatStyle(date: .omitted, time: time, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "Ontem, 10:42 · 52 min · Google Meet · Marina Alves, Priya Nair".
    static func details(of meeting: Meeting, clock: MeetingsClock) -> String {
        var parts = [moment(of: meeting, clock: clock)]
        if !meeting.appName.isEmpty { parts.append(meeting.appName) }
        if !meeting.attendees.isEmpty { parts.append(meeting.attendees.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}
