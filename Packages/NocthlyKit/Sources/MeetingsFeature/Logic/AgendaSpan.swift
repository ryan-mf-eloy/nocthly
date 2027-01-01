import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import NocthlyCore

/// The days that one view of the agenda shows.
nonisolated struct AgendaSpan: Hashable, Sendable {
    var view: AgendaView
    /// The start of each day, in order.
    var days: [Date]
    var end: Date
    /// The day it was made for.
    var anchor: Date

    /// `nil` for the list of what comes next, which has no days of its own.
    init?(_ view: AgendaView, around date: Date, calendar: Calendar) {
        let day = calendar.startOfDay(for: date)
        let start: Date, count: Int
        switch view {
        case .upcoming: return nil
        case .day: (start, count) = (day, 1)
        case .week: (start, count) = (calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day, 7)
        case .month:
            let first = calendar.dateInterval(of: .month, for: day)?.start ?? day
            // Always six weeks, so the panel stays still from one month to the next.
            (start, count) = (calendar.dateInterval(of: .weekOfYear, for: first)?.start ?? first, 42)
        }
        self.view = view
        anchor = day
        days = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        end = calendar.date(byAdding: .day, value: count, to: start) ?? start.addingTimeInterval(Double(count) * 86_400)
    }

    var start: Date { days.first ?? anchor }

    /// The day to look at after going `step` views ahead.
    func moved(by step: Int, calendar: Calendar) -> Date {
        switch view {
        case .upcoming: anchor
        case .day: calendar.date(byAdding: .day, value: step, to: anchor) ?? anchor
        case .week: calendar.date(byAdding: .day, value: 7 * step, to: anchor) ?? anchor
        // The 31st would skip February.
        case .month: calendar.date(byAdding: .month, value: step, to: calendar.dateInterval(of: .month, for: anchor)?.start ?? anchor) ?? anchor
        }
    }

    func contains(_ date: Date) -> Bool { date >= start && date < end }

    /// Whether the day is of the month in view, and not of its neighbours.
    func isMain(_ day: Date, calendar: Calendar) -> Bool { view != .month || calendar.isDate(day, equalTo: anchor, toGranularity: .month) }
}

/// Something at a time: an event, with the meeting that was assisted in it, or a meeting that had no event.
nonisolated struct AgendaItem: Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var colorHex: String
    var event: CalendarEvent?
    var meeting: Meeting?

    var isUnanswered: Bool { event?.isUnanswered ?? false }

    init(_ event: CalendarEvent, meeting: Meeting?) {
        id = event.id
        title = event.title
        start = event.start
        end = event.end
        isAllDay = event.isAllDay
        colorHex = event.colorHex
        self.event = event
        self.meeting = meeting
    }

    init(_ meeting: Meeting) {
        id = meeting.id.uuidString
        title = meeting.title
        start = meeting.startedAt
        end = meeting.endedAt ?? meeting.startedAt.addingTimeInterval(1800)
        colorHex = meeting.event?.colorHex ?? ""
        self.meeting = meeting
    }

    /// A meeting takes the place of its event, which may be gone from the calendar.
    static func all(_ events: [CalendarEvent], meetings: [Meeting]) -> [AgendaItem] {
        let linked = Dictionary(meetings.compactMap { meeting in meeting.event.map { ($0.id, meeting) } }) { first, _ in first }
        let known = Set(events.map(\.id))
        let loose = meetings.filter { meeting in meeting.event.map { !known.contains($0.id) } ?? true }
        return (events.map { AgendaItem($0, meeting: linked[$0.id]) } + loose.map(AgendaItem.init))
            .sorted { ($0.start, $1.end, $0.title) < ($1.start, $0.end, $1.title) }
    }

    /// Something of no length still is somewhere.
    func touches(_ start: Date, _ end: Date) -> Bool { self.start < end && (self.end > start || self.start >= start) }

    /// Shown above the hours: it has none, or it takes more than a day.
    var isLong: Bool { isAllDay || end.timeIntervalSince(start) >= 86_400 }
}

/// Where the events of a day stand in its hours. The ones at the same time share the width.
nonisolated struct DayColumn: Hashable, Sendable {
    struct Slot: Hashable, Identifiable, Sendable {
        var item: AgendaItem
        var column: Int
        var columns: Int
        /// In hours from midnight.
        var top: Double
        var bottom: Double
        var id: String { item.id }
    }

    /// Shorter ones would leave no room for a name.
    static let shortest = 0.45
    var slots: [Slot] = []

    init(_ items: [AgendaItem], day: Date, calendar: Calendar) {
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return }
        /// By the clock on the wall, so that nothing moves on the day it changes.
        func hour(_ date: Date) -> Double {
            if date <= day { return 0 }
            if date >= next { return 24 }
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        }
        var group: [Slot] = [], ends: [Double] = []
        func close() {
            slots += group.map { slot in
                var slot = slot
                slot.columns = ends.count
                return slot
            }
            (group, ends) = ([], [])
        }
        let timed = items.filter { !$0.isLong && $0.touches(day, next) }
        for item in timed.sorted(by: { ($0.start, $1.end) < ($1.start, $0.end) }) {
            let top = min(hour(item.start), 24 - Self.shortest), bottom = max(hour(item.end), top + Self.shortest)
            if ends.allSatisfy({ $0 <= top }) { close() }
            let column = ends.firstIndex { $0 <= top } ?? ends.count
            if column == ends.count { ends.append(bottom) } else { ends[column] = bottom }
            group.append(Slot(item: item, column: column, columns: 1, top: top, bottom: bottom))
        }
        close()
    }
}

/// What lasts whole days, as bars over the columns of the days.
nonisolated struct LongLane: Hashable, Sendable {
    struct Bar: Hashable, Identifiable, Sendable {
        var item: AgendaItem
        var first: Int
        var count: Int
        var lane: Int
        var id: String { item.id }
    }

    static let limit = 3
    var bars: [Bar] = []
    var lanes: Int { (bars.map(\.lane).max() ?? -1) + 1 }
    /// How many did not fit on each day.
    var hidden: [Int: Int] = [:]

    init(_ items: [AgendaItem], span: AgendaSpan) {
        var ends: [Int] = []
        for item in items where item.isLong && item.touches(span.start, span.end) {
            let days = span.days.indices.filter { index in
                item.touches(span.days[index], index + 1 < span.days.count ? span.days[index + 1] : span.end)
            }
            guard let first = days.first, let last = days.last else { continue }
            let lane = ends.firstIndex { $0 < first } ?? ends.count
            guard lane < Self.limit else {
                for day in first...last { hidden[day, default: 0] += 1 }
                continue
            }
            if lane == ends.count { ends.append(last) } else { ends[lane] = last }
            bars.append(Bar(item: item, first: first, count: last - first + 1, lane: lane))
        }
    }
}
