import Foundation
import NocthlyCore

/// Short dates in the language of the interface, which can differ from the system's.
nonisolated enum NoteDates {
    private enum Age {
        case now, minutes(Int), hours(Int), yesterday, day(String)
        /// In the last seven days.
        case weekday(String, day: String)

        init(_ date: Date, now: Date, calendar: Calendar) {
            let seconds = now.timeIntervalSince(date)
            // A clock slightly ahead, e.g. on a file edited on another Mac, still reads as now.
            if (-60..<60).contains(seconds) {
                self = .now
            } else if (60..<3600).contains(seconds) {
                self = .minutes(Int(seconds / 60))
            } else if seconds > 0, calendar.isDate(date, inSameDayAs: now) {
                self = .hours(Int(seconds / 3600))
            } else if let previous = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: previous) {
                self = .yesterday
            } else {
                let day = NoteDates.day(date, now: now, calendar: calendar)
                // The same weekday of the last week would read as today.
                let week = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))
                self = seconds > 0 && week.map { date >= $0 } == true ? .weekday(NoteDates.weekday(date, calendar: calendar), day: day) : .day(day)
            }
        }
    }

    /// For the list: "agora", "5 min", "3 h", "ontem", "seg", "14 jan".
    static func short(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        switch Age(date, now: now, calendar: calendar) {
        case .now: L("agora", "now")
        case .minutes(let count): "\(count) min"
        case .hours(let count): "\(count) h"
        case .yesterday: L("ontem", "yesterday")
        case .weekday(let name, _): name
        case .day(let day): day
        }
    }

    /// For the menu and VoiceOver.
    static func edited(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        switch Age(date, now: now, calendar: calendar) {
        case .now: L("Editada agora", "Edited just now")
        case .minutes(let count): L("Editada há \(count) min", "Edited \(count) min ago")
        case .hours(let count): L("Editada há \(count) h", "Edited \(count) h ago")
        case .yesterday: L("Editada ontem", "Edited yesterday")
        case .day(let day), .weekday(_, let day): L("Editada em \(day)", "Edited \(day)")
        }
    }

    private static func weekday(_ date: Date, calendar: Calendar) -> String {
        var calendar = calendar
        calendar.locale = AppLanguage.current.locale
        let index = calendar.component(.weekday, from: date) - 1
        guard calendar.shortWeekdaySymbols.indices.contains(index) else { return "" }
        return calendar.shortWeekdaySymbols[index].replacing(".", with: "")
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        var calendar = calendar
        calendar.locale = AppLanguage.current.locale
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        guard let day = parts.day, let month = parts.month, let year = parts.year,
              calendar.shortMonthSymbols.indices.contains(month - 1) else { return "" }
        let name = calendar.shortMonthSymbols[month - 1].replacing(".", with: "")
        let text = L("\(day) \(name)", "\(name) \(day)")
        return year == calendar.component(.year, from: now) ? text : L("\(text) \(year)", "\(text), \(year)")
    }
}
