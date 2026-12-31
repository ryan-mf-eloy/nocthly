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

    /// "14:30 – 15:15 · em 18 min", or "até 11:00" once it has started.
    func summary(of event: CalendarEvent) -> String {
        if isRunning(event) { return L("Agora, até \(clock(event.end))", "Now, until \(clock(event.end))") }
        let hours = event.end > event.start ? "\(clock(event.start)) – \(clock(event.end))" : clock(event.start)
        if let wait = wait(until: event.start) { return "\(hours) · \(wait)" }
        switch days(to: event.start) {
        case 0: return hours
        case 1: return L("Amanhã, \(hours)", "Tomorrow, \(hours)")
        default: return "\(event.start.formatted(style.weekday(.wide))), \(hours)"
        }
    }

    /// From ten minutes before the start until the end.
    func isJoinable(_ event: CalendarEvent) -> Bool {
        event.start.addingTimeInterval(-600) <= now && now < event.end
    }

    func isRunning(_ event: CalendarEvent) -> Bool { event.start <= now && now < event.end }

    /// "em 18 min" within the next hour.
    private func wait(until date: Date) -> String? {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes <= 60 else { return nil }
        return minutes <= 1 ? L("em 1 min", "in 1 min") : L("em \(minutes) min", "in \(minutes) min")
    }

    /// Short enough for the second line of a small card.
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
