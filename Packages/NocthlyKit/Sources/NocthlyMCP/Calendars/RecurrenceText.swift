import Foundation

/// The rules of a series as RFC 5545 writes them: `RRULE:FREQ=WEEKLY;BYDAY=TU,TH`, `EXDATE;TZID=…:20260122T100000`.
struct RecurrenceText {
    private var rules: [Calendar.RecurrenceRule] = []
    private var extra: [Date] = []
    private var excluded: Set<Date> = []

    init(_ lines: [String], timeZone: TimeZone) {
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].split(separator: ";").map(String.init), value = String(line[line.index(after: colon)...])
            let zone = name.dropFirst().first { $0.hasPrefix("TZID=") }.flatMap { TimeZone(identifier: String($0.dropFirst(5))) } ?? timeZone
            switch name.first?.uppercased() {
            case "RRULE": if let rule = Self.rule(value, timeZone: zone) { rules.append(rule) }
            case "RDATE": extra += value.split(separator: ",").compactMap { Self.date($0, timeZone: zone) }
            case "EXDATE": excluded.formUnion(value.split(separator: ",").compactMap { Self.date($0, timeZone: zone) })
            default: break
            }
        }
    }

    /// When the occurrences start that touch `period`, each lasting `length`.
    func starts(from first: Date, touching period: DateInterval, lasting length: TimeInterval) -> [Date] {
        let range = period.start.addingTimeInterval(-length)..<period.end
        // Nobody has a thousand in the days of an agenda, but a rule can be anything.
        let repeated = rules.flatMap { Array($0.recurrences(of: first, in: range).prefix(1000)) }
        return Set(repeated + (extra + [first]).filter(range.contains)).subtracting(excluded)
            .filter { $0 < period.end && $0.addingTimeInterval(length) > period.start }.sorted()
    }

    private static func rule(_ text: String, timeZone: TimeZone) -> Calendar.RecurrenceRule? {
        let parts = text.split(separator: ";").reduce(into: [String: String]()) { parts, part in
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { parts[pair[0].uppercased()] = pair[1].uppercased() }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // Weeks start on Monday unless the rule says otherwise.
        calendar.firstWeekday = parts["WKST"].flatMap(weekday).map(number) ?? 2
        let frequency: Calendar.RecurrenceRule.Frequency? = switch parts["FREQ"] {
        case "DAILY": .daily
        case "WEEKLY": .weekly
        case "MONTHLY": .monthly
        case "YEARLY": .yearly
        default: nil
        }
        guard let frequency else { return nil }
        var rule = Calendar.RecurrenceRule(calendar: calendar, frequency: frequency)
        rule.interval = max(parts["INTERVAL"].flatMap { Int($0) } ?? 1, 1)
        if let count = parts["COUNT"].flatMap({ Int($0) }) {
            rule.end = .afterOccurrences(count)
        } else if let until = parts["UNTIL"].flatMap({ date($0[...], timeZone: timeZone) }) {
            // A plain day counts whole.
            rule.end = .afterDate(parts["UNTIL"]?.contains("T") == true ? until : until.addingTimeInterval(86_399))
        }
        func numbers(_ key: String) -> [Int] { parts[key]?.split(separator: ",").compactMap { Int($0) } ?? [] }
        rule.weekdays = parts["BYDAY"]?.split(separator: ",").compactMap { day in
            guard let weekday = weekday(String(day.suffix(2))) else { return nil }
            return Int(day.dropLast(2)).map { .nth($0, weekday) } ?? .every(weekday)
        } ?? []
        rule.daysOfTheMonth = numbers("BYMONTHDAY")
        rule.months = numbers("BYMONTH").map { Calendar.RecurrenceRule.Month($0) }
        rule.setPositions = numbers("BYSETPOS")
        return rule
    }

    private static func weekday(_ text: String) -> Locale.Weekday? {
        switch text {
        case "SU": .sunday
        case "MO": .monday
        case "TU": .tuesday
        case "WE": .wednesday
        case "TH": .thursday
        case "FR": .friday
        case "SA": .saturday
        default: nil
        }
    }

    private static func number(_ weekday: Locale.Weekday) -> Int {
        switch weekday {
        case .sunday: 1
        case .monday: 2
        case .tuesday: 3
        case .wednesday: 4
        case .thursday: 5
        case .friday: 6
        case .saturday: 7
        @unknown default: 2
        }
    }

    /// `20260122`, `20260122T100000` or `20260122T130000Z`
    private static func date(_ text: Substring, timeZone: TimeZone) -> Date? {
        guard let match = text.wholeMatch(of: /(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?/) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = match.7 != nil ? .gmt : timeZone
        return calendar.date(from: DateComponents(
            year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: match.4.flatMap { Int($0) } ?? 0,
            minute: match.5.flatMap { Int($0) } ?? 0, second: match.6.flatMap { Int($0) } ?? 0
        ))
    }
}
