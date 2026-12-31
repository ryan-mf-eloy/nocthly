import Foundation

/// The time and calendar the screen works with. Scenes and tests freeze it.
nonisolated struct MeetingsClock: Sendable {
    var now: @Sendable () -> Date
    var calendar: Calendar

    init(now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .autoupdatingCurrent) {
        self.now = now
        self.calendar = calendar
    }

    static func fixed(_ date: Date, timeZone: TimeZone? = nil) -> MeetingsClock {
        var calendar = Calendar(identifier: .gregorian)
        if let timeZone { calendar.timeZone = timeZone }
        return MeetingsClock(now: { date }, calendar: calendar)
    }
}
