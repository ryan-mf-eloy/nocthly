import Foundation

/// Dates as models write and read them: ISO 8601 in the person's time zone.
struct ToolDates: Sendable {
    var calendar: Calendar

    init(timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    /// Accepts "2026-12-30", "2026-12-30T15:00", with optional seconds, and with "Z" or an offset.
    func parse(_ text: String) -> (date: Date, hasTime: Bool)? {
        let text = text.trimmingCharacters(in: .whitespaces)
        let halves = text.split(maxSplits: 1, whereSeparator: { $0 == "T" || $0 == "t" || $0 == " " })
        guard let first = halves.first, let day = numbers(first, separator: "-", count: 3...3) else { return nil }
        var parts = DateComponents(year: day[0], month: day[1], day: day[2])
        guard halves.count == 2 else { return date(parts, calendar).map { ($0, false) } }

        var time = halves[1]
        var calendar = calendar
        if time.hasSuffix("Z") || time.hasSuffix("z") {
            time = time.dropLast()
            calendar.timeZone = .gmt
        } else if let sign = time.lastIndex(where: { $0 == "+" || $0 == "-" }) {
            let digits = time[time.index(after: sign)...].filter { $0 != ":" }
            guard (digits.count == 2 || digits.count == 4), let hours = Int(digits.prefix(2)),
                  let minutes = digits.count == 4 ? Int(digits.suffix(2)) : 0,
                  let zone = TimeZone(secondsFromGMT: (time[sign] == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)) else { return nil }
            time = time[..<sign]
            calendar.timeZone = zone
        }
        if let fraction = time.firstIndex(of: ".") { time = time[..<fraction] }
        guard let clock = numbers(time, separator: ":", count: 2...3) else { return nil }
        parts.hour = clock[0]
        parts.minute = clock[1]
        parts.second = clock.count == 3 ? clock[2] : 0
        return date(parts, calendar).map { ($0, true) }
    }

    /// "Wed 2026-12-30 15:00"
    func text(_ date: Date, withTime: Bool = true) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: date)
        let weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][((parts.weekday ?? 1) - 1) % 7]
        let day = "\(weekday) \(padded(parts.year, 4))-\(padded(parts.month, 2))-\(padded(parts.day, 2))"
        return withTime ? "\(day) \(padded(parts.hour, 2)):\(padded(parts.minute, 2))" : day
    }

    /// Rejects dates that do not exist instead of rolling February 30 into March.
    private func date(_ parts: DateComponents, _ calendar: Calendar) -> Date? {
        guard let date = calendar.date(from: parts) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == parts.year, back.month == parts.month, back.day == parts.day,
              (0...23).contains(parts.hour ?? 0), (0...59).contains(parts.minute ?? 0), (0...60).contains(parts.second ?? 0) else { return nil }
        return date
    }

    private func numbers(_ text: Substring, separator: Character, count: ClosedRange<Int>) -> [Int]? {
        let parts = text.split(separator: separator, omittingEmptySubsequences: false).map { Int($0) }
        guard count.contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }
    }

    private func padded(_ number: Int?, _ width: Int) -> String {
        let digits = String(number ?? 0)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
