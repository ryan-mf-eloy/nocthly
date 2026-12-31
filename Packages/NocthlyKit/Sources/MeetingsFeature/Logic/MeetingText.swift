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
    static var noAnswer: String { L("Não consegui preparar uma sugestão a tempo.", "Could not prepare a suggestion in time.") }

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

    static func appName(of meeting: Meeting) -> String {
        meeting.appName.isEmpty ? L("Neste Mac", "On this Mac") : meeting.appName
    }

    static func title(of meeting: Meeting) -> String {
        let title = meeting.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? L("Reunião sem título", "Untitled meeting") : title
    }

    /// The first sentence worth reading in a Markdown summary, as plain text in one line.
    static func firstLine(ofSummary summary: String) -> String? {
        for line in summary.split(whereSeparator: \.isNewline) {
            var text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.hasPrefix("#") || text.hasPrefix("```") || text.allSatisfy({ "-*_=".contains($0) }) { continue }
            if let marker = text.prefixMatch(of: /(?:[-*+•>]|\d{1,2}[.)])\s+(?:\[[ xX]\]\s+)?/) { text.removeSubrange(marker.range) }
            text = plain(text)
            if !text.isEmpty { return text }
        }
        return nil
    }

    /// Drops the Markdown that sits inside a line.
    static func plain(_ markdown: String) -> String {
        markdown
            .replacing(/!?\[([^\]]*)\]\([^)]*\)/) { $0.output.1 }
            .replacing(/\*\*|__|`|~~/, with: "")
            .replacing(/(^|[\s(])[*_](\S)/) { "\($0.output.1)\($0.output.2)" }
            .replacing(/(\S)[*_]($|[\s).,;:!?])/) { "\($0.output.1)\($0.output.2)" }
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Clock

    /// "10:42" or "10:42 AM".
    static func time(_ date: Date, clock: MeetingsClock) -> String {
        date.formatted(style(clock, time: .shortened))
    }

    /// "15:00 – 15:45" or "3:00 – 3:45 PM".
    static func range(from start: Date, to end: Date, clock: MeetingsClock) -> String {
        Date.IntervalFormatStyle(
            date: .omitted, time: .shortened, locale: AppLanguage.current.locale, calendar: clock.calendar,
            timeZone: clock.calendar.timeZone
        ).format(start..<max(start, end))
    }

    /// "Hoje", "Ontem", "Quinta-feira, 14 de janeiro", with the year when it is another one.
    static func day(_ date: Date, clock: MeetingsClock) -> String {
        let now = clock.now(), calendar = clock.calendar
        let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch distance {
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

    private static func style(_ clock: MeetingsClock, time: Date.FormatStyle.TimeStyle? = nil) -> Date.FormatStyle {
        let locale = AppLanguage.current.locale, calendar = clock.calendar
        guard let time else { return Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }
        return Date.FormatStyle(date: .omitted, time: time, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "Ontem, 10:42 · 52 min · Google Meet · Marina Alves, Priya Nair".
    static func details(of meeting: Meeting, clock: MeetingsClock) -> String {
        var parts = ["\(day(meeting.startedAt, clock: clock)), \(time(meeting.startedAt, clock: clock))"]
        if let duration = duration(of: meeting) { parts.append(duration) }
        if !meeting.appName.isEmpty { parts.append(meeting.appName) }
        if !meeting.attendees.isEmpty { parts.append(meeting.attendees.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}
