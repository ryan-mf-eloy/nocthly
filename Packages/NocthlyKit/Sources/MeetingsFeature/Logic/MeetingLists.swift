import Foundation
import NocthlyCore

/// Past meetings of one day.
nonisolated struct MeetingDay: Hashable, Identifiable, Sendable {
    /// Start of the day.
    var id: Date
    var title: String
    var meetings: [Meeting]

    /// Most recent day first, most recent meeting first.
    static func group(_ meetings: [Meeting], clock: MeetingsClock) -> [MeetingDay] {
        Dictionary(grouping: meetings) { clock.calendar.startOfDay(for: $0.startedAt) }
            .map { day, meetings in
                MeetingDay(id: day, title: MeetingText.day(day, clock: clock), meetings: meetings.sorted { $0.startedAt > $1.startedAt })
            }
            .sorted { $0.id > $1.id }
    }
}

/// What is still ahead today and tomorrow.
nonisolated struct AgendaDay: Hashable, Identifiable, Sendable {
    /// Start of the day.
    var id: Date
    var title: String
    var events: [CalendarEvent]

    /// Until midnight of tomorrow.
    static func interval(clock: MeetingsClock) -> (start: Date, end: Date) {
        let now = clock.now()
        let today = clock.calendar.startOfDay(for: now)
        return (now, clock.calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(172_800))
    }

    static func upcoming(_ events: [CalendarEvent], clock: MeetingsClock) -> [AgendaDay] {
        let (now, end) = interval(clock: clock)
        let ahead = events.filter { !$0.isAllDay && $0.end > now && $0.start < end }
        return Dictionary(grouping: ahead) { clock.calendar.startOfDay(for: max($0.start, now)) }
            .map { day, events in
                AgendaDay(id: day, title: MeetingText.day(day, clock: clock), events: events.sorted { ($0.start, $0.title) < ($1.start, $1.title) })
            }
            .sorted { $0.id < $1.id }
    }
}

/// How close an event is, to decide what its card offers.
nonisolated enum EventMoment: Hashable, Sendable {
    case now
    /// Starts in this many minutes, a quarter of an hour at most.
    case soon(minutes: Int)
    case later

    init(_ event: CalendarEvent, at now: Date) {
        let wait = event.start.timeIntervalSince(now)
        if wait <= 0, event.end > now {
            self = .now
        } else if wait > 0, wait <= 15 * 60 {
            self = .soon(minutes: max(1, Int((wait / 60).rounded(.up))))
        } else {
            self = .later
        }
    }

    var label: String? {
        switch self {
        case .now: L("Agora", "Now")
        case .soon(let minutes): L("Em \(minutes) min", "In \(minutes) min")
        case .later: nil
        }
    }
}

nonisolated extension CalendarEvent {
    /// A lunch block is an event, not a meeting to assist.
    var isMeeting: Bool { joinURL != nil || !attendees.isEmpty }
}
