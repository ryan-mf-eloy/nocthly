import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import NocthlyCore

/// Past meetings under one caption: the last week together, then month by month.
nonisolated struct MeetingGroup: Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var meetings: [Meeting]

    /// Most recent first.
    static func build(_ meetings: [Meeting], clock: MeetingsClock) -> [MeetingGroup] {
        let calendar = clock.calendar
        let today = calendar.startOfDay(for: clock.now())
        let recent = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var groups: [MeetingGroup] = []
        for meeting in meetings.sorted(by: { $0.startedAt > $1.startedAt }) {
            let isRecent = meeting.startedAt >= recent
            let parts = calendar.dateComponents([.year, .month], from: meeting.startedAt)
            let id = isRecent ? "recent" : "\(parts.year ?? 0)-\(parts.month ?? 0)"
            if groups.last?.id == id {
                groups[groups.count - 1].meetings.append(meeting)
            } else {
                let title = isRecent ? L("Anteriores", "Earlier") : MeetingText.month(meeting.startedAt, clock: clock)
                groups.append(MeetingGroup(id: id, title: title, meetings: [meeting]))
            }
        }
        return groups
    }
}

/// What a line of the list tells about a meeting besides its title.
nonisolated struct MeetingFacts: Hashable, Sendable {
    var openTasks = 0
    var decisions = 0
    /// Who was invited or, without an invitation, who was heard.
    var people: [String] = []

    init(_ record: MeetingRecord) {
        openTasks = record.insights.count { $0.kind == .actionItem && !$0.isDone }
        decisions = record.insights.count { $0.kind == .decision && !$0.isDone }
        people = Self.people(in: record)
    }

    static func people(in record: MeetingRecord) -> [String] {
        guard record.meeting.attendees.isEmpty else { return record.meeting.attendees }
        var names: [String] = []
        for case .named(let name) in record.segments.lazy.map(TranscriptSpeaker.init) where !names.contains(name) { names.append(name) }
        return names
    }

    /// The one number worth saying: what is left to do, what was decided, or how long it took.
    static func telling(_ facts: MeetingFacts?, of meeting: Meeting) -> String {
        if let tasks = facts?.openTasks, tasks > 0 { return tasks == 1 ? L("1 tarefa", "1 task") : L("\(tasks) tarefas", "\(tasks) tasks") }
        if let decisions = facts?.decisions, decisions > 0 {
            return decisions == 1 ? L("1 decisão", "1 decision") : L("\(decisions) decisões", "\(decisions) decisions")
        }
        return MeetingText.duration(of: meeting) ?? ""
    }
}

/// What is still ahead on one day.
nonisolated struct AgendaDay: Hashable, Identifiable, Sendable {
    /// Start of the day.
    var id: Date
    var events: [CalendarEvent]

    /// Until midnight of tomorrow.
    static func interval(clock: MeetingsClock) -> (start: Date, end: Date) {
        let now = clock.now()
        let today = clock.calendar.startOfDay(for: now)
        return (now, clock.calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(172_800))
    }

    /// Today, or tomorrow once nothing is left of today.
    static func next(_ events: [CalendarEvent], clock: MeetingsClock) -> AgendaDay? {
        let (now, end) = interval(clock: clock)
        let ahead = events.filter { !$0.isAllDay && $0.end > now && $0.start < end }
        return Dictionary(grouping: ahead) { clock.calendar.startOfDay(for: max($0.start, now)) }
            .map { AgendaDay(id: $0, events: $1.sorted { ($0.start, $0.title) < ($1.start, $1.title) }) }
            .min { $0.id < $1.id }
    }

    /// The subject of the screen until the person picks another: the next thing that can be assisted.
    func subject(at now: Date) -> CalendarEvent? {
        let meetings = events.filter(\.isMeeting)
        // The one that is about to begin matters more than the one that is halfway through.
        return meetings.first { EventMoment($0, at: now) == .soon } ?? meetings.first
    }
}

/// How close an event is, to decide what it offers.
nonisolated enum EventMoment: Hashable, Sendable {
    case now
    /// Starts within a quarter of an hour.
    case soon
    case later

    init(_ event: CalendarEvent, at now: Date) {
        let wait = event.start.timeIntervalSince(now)
        if wait <= 0, event.end > now {
            self = .now
        } else if wait > 0, wait <= 15 * 60 {
            self = .soon
        } else {
            self = .later
        }
    }
}

nonisolated extension CalendarEvent {
    /// A lunch block is an event, not a meeting to assist.
    var isMeeting: Bool { joinURL != nil || !attendees.isEmpty }
}

/// The events of a day, in order, hanging from a line of time, each as wide as it is long.
nonisolated struct DayLine: Hashable, Sendable {
    struct Slot: Hashable, Identifiable, Sendable {
        var event: CalendarEvent
        var x: CGFloat
        var width: CGFloat
        var id: String { event.id }
    }

    var slots: [Slot]
    /// Where now is. `nil` on another day.
    var now: CGFloat?

    static let gap: CGFloat = 6
    private static let minimumWidth: CGFloat = 40

    /// Events never overlap: one that starts during another is pushed to the right of it.
    /// - Parameter isToday: with now on the line; another day starts at its first event.
    init(events: [CalendarEvent], now: Date, isToday: Bool, width: CGFloat) {
        slots = []
        guard let first = events.map(\.start).min(), let last = events.map(\.end).max(), width > 0 else { return }
        let origin = isToday ? min(first, now) : first
        // At least an afternoon, or a single event would take the whole line.
        let scale = width / max(last.timeIntervalSince(origin), 5 * 3600)
        let room = width - Self.gap * CGFloat(events.count - 1)
        var widths = events.map { max($0.end.timeIntervalSince($0.start) * scale - Self.gap, Self.minimumWidth) }
        // Simultaneous events can ask for more than there is.
        let excess = widths.reduce(0, +) / room
        if excess > 1 { widths = widths.map { $0 / excess } }

        for (event, width) in zip(events, widths) {
            let x = max(event.start.timeIntervalSince(origin) * scale, slots.last.map { $0.x + $0.width + Self.gap } ?? 0)
            slots.append(Slot(event: event, x: x, width: width))
        }
        // What was pushed past the end comes back, and pushes the ones before it.
        var limit = width
        for index in slots.indices.reversed() {
            slots[index].x = max(0, min(slots[index].x, limit - slots[index].width))
            limit = slots[index].x - Self.gap
        }
        if isToday { self.now = max(0, now.timeIntervalSince(origin) * scale) }
    }
}
