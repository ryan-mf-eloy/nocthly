import Foundation
import NocthlyCore

/// Times as Home shows them. No views, so it is tested without a screen.
nonisolated struct HomeTime: Sendable {
    var now: Date
    var locale: Locale
    var calendar: Calendar

    init(now: Date, locale: Locale = AppLanguage.current.locale, calendar: Calendar = .current) {
        self.now = now
        self.locale = locale
        self.calendar = calendar
    }

    /// The hour in large digits. `half` is "AM" or "PM" where the clock has twelve hours.
    func hour(of date: Date) -> (digits: String, half: String?) {
        let parts = clock(date).split(whereSeparator: \.isWhitespace).map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts[1] : nil)
    }

    /// How long until it, or until when it goes on.
    func wait(for event: CalendarEvent) -> String {
        if isRunning(event) { return L("agora, até \(clock(event.end))", "now, until \(clock(event.end))") }
        let minutes = max(Int((event.start.timeIntervalSince(now) / 60).rounded(.up)), 1)
        switch days(to: event.start) {
        case _ where minutes < 60: return L("em \(minutes) min", "in \(minutes) min")
        case 0:
            let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
            // Far away, a quarter of an hour tells nothing.
            if hours > 1 || rest == 0 { return L("em \(minutes / 60) h", "in \(minutes / 60) h") }
            let more = String(format: "%02d", rest)
            return L("em 1 h \(more)", "in 1 h \(more)")
        case 1: return L("amanhã", "tomorrow")
        default: return event.start.formatted(style.weekday(.wide))
        }
    }

    /// "quinta, 31 de dezembro"
    var today: String {
        let day = now.formatted(style.weekday(.wide).day().month(.wide))
        // What people say, and half as long.
        return day.replacingOccurrences(of: "-feira", with: "")
    }

    /// "31 de dez.", where there is no room for all of it.
    var shortToday: String { now.formatted(style.day().month(.abbreviated)) }

    /// From ten minutes before the start until the end.
    func isJoinable(_ event: CalendarEvent) -> Bool {
        event.start.addingTimeInterval(-600) <= now && now < event.end
    }

    func isRunning(_ event: CalendarEvent) -> Bool { event.start <= now && now < event.end }

    /// Short enough to go at the end of a row.
    func age(of date: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return L("agora", "just now") }
        if seconds < 3600 { return L("há \(Int(seconds / 60)) min", "\(Int(seconds / 60)) min ago") }
        switch days(to: date) {
        case 0: return L("há \(Int(seconds / 3600)) h", "\(Int(seconds / 3600)) h ago")
        case -1: return L("ontem", "yesterday")
        case -6 ... -2: return date.formatted(style.weekday(.wide))
        default: return date.formatted(style.day().month(.abbreviated))
        }
    }

    /// "4:18", "1:02:03"
    func elapsed(since start: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let tail = String(format: "%02d", seconds % 60)
        guard seconds >= 3600 else { return "\(seconds / 60):\(tail)" }
        return "\(seconds / 3600):\(String(format: "%02d", seconds / 60 % 60)):\(tail)"
    }

    private func clock(_ date: Date) -> String { date.formatted(style.hour().minute()) }

    private func days(to date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }
}
