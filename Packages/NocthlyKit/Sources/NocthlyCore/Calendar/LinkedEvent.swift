import Foundation

/// The event of the calendar that a meeting or a note belongs to, as it was then: the event can change, or go away with
/// its account.
public struct LinkedEvent: Codable, Hashable, Identifiable, Sendable {
    /// `CalendarEvent.id`
    public var id: String
    /// Empty when nobody knows it any more.
    public var title: String
    public var start: Date
    public var end: Date
    public var calendarName: String
    /// "#RRGGBB", or empty.
    public var colorHex: String

    public init(id: String, title: String = "", start: Date, end: Date, calendarName: String = "", colorHex: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.calendarName = calendarName
        self.colorHex = colorHex
    }

    public init(_ event: CalendarEvent) {
        self.init(
            id: event.id, title: event.title, start: event.start, end: event.end, calendarName: event.calendarName, colorHex: event.colorHex
        )
    }

    public var series: String { Self.series(of: id) }

    /// Every occurrence of an event has the same identifier, followed by its own.
    public static func series(of eventID: String) -> String {
        String(eventID.lastIndex(of: "@").map { eventID[..<$0] } ?? eventID[...])
    }
}

extension CalendarEvent {
    /// Other people or a call are part of it. A block such as "Focus time" is not a meeting.
    public var isWithOthers: Bool { !isAllDay && isShared != true && reply != .declined && (!attendees.isEmpty || joinURL != nil) }
}

extension Sequence<CalendarEvent> {
    /// The meeting going on, for what is written meanwhile. With two at the same time nobody knows which, so none.
    public func meeting(at now: Date) -> CalendarEvent? {
        let running = filter { $0.isWithOthers && $0.start <= now && $0.end > now }
        return running.count == 1 ? running[0] : nil
    }
}

extension CalendarService {
    /// What something of that moment may belong to: the other events of its day, the nearest first.
    public func candidates(near moment: Date, calendar: Calendar = .current) async -> [CalendarEvent] {
        let day = calendar.startOfDay(for: moment)
        let events = try? await events(from: day, to: calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400), patience: .seconds(3))
        func distance(_ event: CalendarEvent) -> TimeInterval { Swift.max(event.start.timeIntervalSince(moment), moment.timeIntervalSince(event.end), 0) }
        return (events ?? []).filter { !$0.isAllDay }.sorted { (distance($0), $0.start) < (distance($1), $1.start) }
    }

    /// The meeting going on, for a note that begins now. It is asked for in passing, so nobody waits long.
    public func meetingNow(_ now: Date = Date()) async -> CalendarEvent? {
        let events = try? await events(from: now.addingTimeInterval(-12 * 3600), to: now.addingTimeInterval(60), patience: .seconds(1))
        return events?.meeting(at: now)
    }
}
