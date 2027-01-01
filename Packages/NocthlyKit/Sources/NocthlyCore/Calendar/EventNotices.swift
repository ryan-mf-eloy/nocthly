import Foundation

/// Decides which event to tell about, and when to look again. It knows no clock: whoever asks says what time it is.
public struct EventNotices: Sendable {
    /// Minutes before an event that the person can choose from.
    public static let leads = [5, 10, 15, 30]

    /// One name of an event at one time, told about for one lead. A meeting that moves is told about again.
    private struct Told: Hashable, Sendable {
        var name: String
        var start: Date
        var lead: Int
    }

    private var told: Set<Told> = []

    public init() {}

    /// The events whose time to be told about has come, the first to begin first. Each lead of an event counts once, and
    /// those that passed together, such as while the Mac slept, are one notice.
    public mutating func take(from events: [CalendarEvent], leads: [Int], now: Date) -> [CalendarEvent] {
        told = told.filter { $0.start > now }
        return events.filter { event in
            guard Self.counts(event, at: now) else { return false }
            let due = leads.filter { Self.moment($0, before: event) <= now && !isTold(event, lead: $0) }
            for lead in due { told.formUnion(Self.names(of: event).map { Told(name: $0, start: event.start, lead: lead) }) }
            return !due.isEmpty
        }.sorted { $0.start < $1.start }
    }

    /// The next moment with something to tell. `nil` when nothing is left in `events`.
    public func next(in events: [CalendarEvent], leads: [Int], now: Date) -> Date? {
        events.lazy.filter { Self.counts($0, at: now) }.flatMap { event in
            leads.lazy.filter { !isTold(event, lead: $0) }.map { Self.moment($0, before: event) }
        }.filter { $0 > now }.min()
    }

    /// Whole minutes until it begins, never less than one.
    public static func minutes(until event: CalendarEvent, now: Date) -> Int {
        max(1, Int((event.start.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// A day has no hour to be told before, the person said no to what was declined, and what somebody shares is theirs.
    private static func counts(_ event: CalendarEvent, at now: Date) -> Bool {
        !event.isAllDay && event.isShared != true && event.reply != .declined && event.start > now
    }

    private static func moment(_ lead: Int, before event: CalendarEvent) -> Date { event.start.addingTimeInterval(-60 * Double(lead)) }

    private func isTold(_ event: CalendarEvent, lead: Int) -> Bool {
        Self.names(of: event).contains { told.contains(Told(name: $0, start: event.start, lead: lead)) }
    }

    /// Two, because the copy of a meeting that is left when an account goes away has another `id`.
    private static func names(of event: CalendarEvent) -> [String] { [event.id] + (event.uid.map { [EventJoin.normalized($0)] } ?? []) }
}
