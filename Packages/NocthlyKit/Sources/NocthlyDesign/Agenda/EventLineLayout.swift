import CoreGraphics
import Foundation

/// Where everything of a day hangs on the line of time. Plain numbers: `x` starts at the left end of the line and
/// `y` at the line itself.
nonisolated struct EventLineLayout: Equatable, Sendable {
    enum Role: Hashable, Sendable {
        /// Over, on a day that is not.
        case past
        /// Going on, or the next one. It hangs the longest.
        case next
        case later
        /// Dashed: free time, or an event that is only a proposal.
        case open
    }

    struct Notch: Equatable, Sendable {
        /// In the list of events.
        var index: Int
        var x: CGFloat
        var width: CGFloat
        /// Where its content starts: 0, or the bottom of what hangs in front of it.
        var top: CGFloat
        var height: CGFloat
        var role: Role
        /// 0 hangs in front.
        var lane: Int

        var bottom: CGFloat { top + height }
        var maxX: CGFloat { x + width }
    }

    struct Hour: Equatable, Sendable {
        var date: Date
        var x: CGFloat
    }

    /// Points for an hour, when there is room.
    static let comfortable: CGFloat = 126
    /// Below this the names no longer fit, and the line scrolls sideways.
    static let tightest: CGFloat = 92
    /// Room for the name, the hours, a face or two and the way in.
    static let nextWidth: CGFloat = 124
    /// The same with something close behind it, which would have to hang lower.
    static let tightNextWidth: CGFloat = 88
    static let openWidth: CGFloat = 208
    /// Room that a notch needs to show everything about it.
    static let openHeight: CGFloat = 126

    /// The time at `x == 0`.
    var start = Date.distantPast
    var scale = comfortable
    /// Of the whole line. More than what was offered when it has to scroll.
    var width: CGFloat = 0
    /// In the order of the events.
    var notches: [Notch] = []
    /// Positions in the list of events that take the whole day.
    var allDay: [Int] = []
    var hours: [Hour] = []
    /// Where the present is, when it is on the line.
    var now: CGFloat?
    /// How much of the line is already behind.
    var elapsed: CGFloat = 0

    /// - Parameters:
    ///   - day: any moment of the day to draw. Without it, the one on which the last event starts: a night shift from the
    ///     evening before is on it too.
    ///   - width: what is offered.
    init(_ events: [NEvent], day: Date? = nil, now: Date, width: CGFloat, calendar: Calendar) {
        self.width = max(width, 1)
        allDay = events.indices.filter { events[$0].isAllDay }
        let timed = events.indices.filter { !events[$0].isAllDay }
        guard let latest = (timed.map { events[$0].start }.max() ?? events.map(\.start).max()) else { return }
        let day = calendar.startOfDay(for: day ?? latest)
        let isToday = calendar.isDate(now, inSameDayAs: day)
        // What goes on after midnight is shown until late in the night.
        let limit = day.addingTimeInterval(30 * 3600)
        func clipped(_ date: Date) -> Date { min(max(date, day), limit) }

        var from = timed.map { clipped(events[$0].start) }.min() ?? day.addingTimeInterval(9 * 3600)
        var to = timed.map { clipped(events[$0].end) }.max() ?? day.addingTimeInterval(14 * 3600)
        if isToday {
            // The present belongs on the line, unless it would leave most of it empty.
            let reach: TimeInterval = 2.5 * 3600
            if now < from, from.timeIntervalSince(now) <= reach { from = now }
            if now > to, now.timeIntervalSince(to) <= reach { to = now }
        }
        from = max(from.addingTimeInterval(-1800), day)
        to = to.addingTimeInterval(1800)
        // The name of the last one fits too.
        if let last = timed.max(by: { events[$0].start < events[$1].start }) {
            let share = Double((Self.textWidth(of: events[last]) + 12) / self.width)
            let begins = clipped(events[last].start)
            if share < 0.5 { to = max(to, begins.addingTimeInterval(begins.timeIntervalSince(from) * share / (1 - share))) }
        }

        var span = to.timeIntervalSince(from) / 3600
        let wanted = Double(self.width / Self.comfortable)
        if span < wanted {
            let missing = (wanted - span) * 3600
            let before = min(missing * 0.4, from.timeIntervalSince(day))
            from = from.addingTimeInterval(-before)
            to = to.addingTimeInterval(missing - before)
            span = wanted
        }
        start = from
        scale = max(self.width / CGFloat(span), Self.tightest)
        self.width = max(self.width, CGFloat(span) * scale)

        notches = Self.hang(events, timed, now: now, isToday: isToday, end: self.width - 10, position: position(of:), clipped: clipped)
        // The next event may be drawn wider than it lasts.
        self.width = max(self.width, (notches.map(\.maxX).max() ?? 0) + 10)
        hours = hourMarks(until: to, calendar: calendar)
        let present = position(of: now)
        if isToday, (0...self.width).contains(present) { self.now = present }
        elapsed = min(max(present, 0), self.width)
    }

    func position(of date: Date) -> CGFloat { CGFloat(date.timeIntervalSince(start) / 3600) * scale }

    /// How far down anything reaches at rest.
    var depth: CGFloat { notches.map(\.bottom).max() ?? 0 }

    private func hourMarks(until end: Date, calendar: Calendar) -> [Hour] {
        var hours: [Hour] = []
        var hour = calendar.dateInterval(of: .hour, for: start)?.start ?? start
        while hour <= max(end, start.addingTimeInterval(Double(width / scale) * 3600)), hours.count < 48 {
            let x = position(of: hour)
            // A label at the very edge would be cut in half.
            if x >= 14, x <= width - 14 { hours.append(Hour(date: hour, x: x)) }
            hour = hour.addingTimeInterval(3600)
        }
        return hours
    }

    // MARK: Hanging

    private static func hang(
        _ events: [NEvent], _ timed: [Int], now: Date, isToday: Bool, end: CGFloat,
        position: (Date) -> CGFloat, clipped: (Date) -> Date
    ) -> [Notch] {
        let ordered = timed.sorted { (events[$0].start, $0) < (events[$1].start, $1) }
        let next = nextEvent(events, ordered, now: now)
        // Without the room taken for a long name.
        var plain: [CGFloat] = []
        var notches = ordered.enumerated().map { place, index -> Notch in
            let event = events[index]
            let x = position(clipped(event.start)) + 1
            let lasting = position(clipped(event.end)) - x - 2
            var room = CGFloat.infinity
            if place + 1 < ordered.count { room = position(clipped(events[ordered[place + 1]].start)) - 2 - x }
            let role: Role = switch event.kind {
            case .free, .proposed: .open
            case .event: index == next ? .next : isToday && event.end <= now ? .past : .later
            }
            // A short one takes the free time after it, so that its name can be read.
            let width = role == .next ? max(lasting, min(nextWidth, max(room, tightNextWidth))) : max(lasting, min(76, room), 26)
            plain.append(width)
            // What is over stays behind the present, and no name makes the line longer.
            let free = role == .next ? 0 : min(room, end - x, role == .past ? position(now) - 16 - x : .infinity)
            return Notch(
                index: index, x: x, width: max(width, min(textWidth(of: event), free)),
                top: 0, height: height(of: event, role), role: role, lane: 0
            )
        }
        func overlap(_ first: Int, _ second: Int) -> Bool {
            notches[first].x < notches[second].maxX - 1 && notches[second].x < notches[first].maxX - 1
        }

        // A long one with shorter ones inside, such as a block of focus, is a shallow shelf from which they hang.
        let shelves = Set(notches.indices.filter { shelf in
            notches.indices.contains { $0 != shelf && overlap(shelf, $0) && plain[shelf] >= plain[$0] * 2 }
        })
        for shelf in shelves where notches[shelf].role != .next { notches[shelf].height = shelfHeight }

        // What overlaps hangs lower, behind what came first.
        func rank(_ notch: Int) -> Int { shelves.contains(notch) ? 0 : notches[notch].role == .next ? 1 : 2 }
        var placed: [Int] = []
        for current in notches.indices.sorted(by: { (rank($0), $0) < (rank($1), $1) }) {
            let above = placed.filter { overlap($0, current) }
            let lane = (0...above.count).first { lane in !above.contains { notches[$0].lane == lane } } ?? 0
            notches[current].lane = lane
            notches[current].top = above.filter { notches[$0].lane < lane }.map { notches[$0].bottom }.max() ?? 0
            placed.append(current)
        }
        return notches.sorted { $0.index < $1.index }
    }

    /// What the person is in, or what comes next: the call that starts in ten minutes says more than the afternoon
    /// of focus around it.
    private static func nextEvent(_ events: [NEvent], _ ordered: [Int], now: Date) -> Int? {
        let real = ordered.filter { events[$0].kind == .event }
        let current = real.last { events[$0].start <= now && events[$0].end > now }
        guard let upcoming = real.first(where: { events[$0].start > now }) else { return current }
        guard let current else { return upcoming }
        let isLong = events[current].end.timeIntervalSince(events[current].start) >= 3 * 3600
        return isLong || events[upcoming].start.timeIntervalSince(now) <= 600 ? upcoming : current
    }

    /// About what the words of a notch that does not come next take, up to the width of the one that does.
    private static func textWidth(of event: NEvent) -> CGFloat {
        let name = CGFloat(event.title.count) * 6.8 + 24
        // A proposal shows both hours.
        return min(event.kind == .proposed ? max(name, 108) : name, nextWidth)
    }

    private static let shelfHeight: CGFloat = 32

    private static func height(of event: NEvent, _ role: Role) -> CGFloat {
        switch role {
        case .past: 36
        case .next: event.people.isEmpty && event.joinURL == nil ? 84 : 116
        case .later, .open: 56
        }
    }

    // MARK: Pointing

    /// The frame of a notch that shows everything about it. It comes to the front, grows to the right and stays on
    /// the line.
    func openFrame(of notch: Notch) -> CGRect {
        let width = max(notch.width, min(Self.openWidth, self.width - 14))
        let x = max(min(notch.x, self.width - width - 7), 7)
        return CGRect(x: x, y: 0, width: width, height: max(notch.bottom, Self.openHeight))
    }

    /// The notch a point belongs to: the one that hangs there at rest, not the open one that may cover it, or the
    /// pointer could never reach the neighbours. Only the buttons at the foot of the open one keep it.
    func notch(at point: CGPoint, open: Int?) -> Int? {
        let frame = open.flatMap { open in notches.first { $0.index == open } }.map(openFrame)
        if let frame, frame.contains(point), point.y > frame.maxY - Self.footHeight { return open }
        let hit = notches.filter { point.x >= $0.x && point.x <= $0.maxX && point.y >= 0 && point.y <= $0.bottom }
            .min { ($0.lane, $0.index) < ($1.lane, $1.index) }
        if let hit { return hit.index }
        return frame?.insetBy(dx: -4, dy: -4).contains(point) == true ? open : nil
    }

    private static let footHeight: CGFloat = 42
}

/// Several days on lines of the same hours.
nonisolated struct DayLinesLayout: Equatable, Sendable {
    struct Mark: Equatable, Sendable {
        var index: Int
        /// From 0 to 1 along the line.
        var start: Double
        var end: Double
    }

    struct Day: Equatable, Identifiable, Sendable {
        var date: Date
        /// Positions in the list of events, in order of time.
        var events: [Int]
        var marks: [Mark]
        /// Where the present is, on the line of today.
        var now: Double?
        var isToday: Bool
        var isPast: Bool
        var id: Date { date }
    }

    var days: [Day] = []

    init(_ events: [NEvent], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let groups = Self.groups(of: events, today: today, calendar)
        guard let first = groups.keys.min(), let last = groups.keys.max() else { return }

        // The working day, and whatever goes beyond it.
        func hour(_ date: Date, from day: Date) -> Double { min(max(date.timeIntervalSince(day) / 3600, 0), 24) }
        var (opens, closes) = (9.0, 19.0)
        for (day, indices) in groups {
            for index in indices where !events[index].takesWholeDays {
                opens = min(opens, hour(events[index].start, from: day).rounded(.down))
                closes = max(closes, hour(events[index].end, from: day).rounded(.up))
            }
        }
        func place(_ date: Date, in day: Date) -> Double {
            min(max((date.timeIntervalSince(day) / 3600 - opens) / (closes - opens), 0), 1)
        }

        days = dates(from: first, to: last, busy: Set(groups.keys), calendar).map { day in
            let indices = (groups[day] ?? []).sorted {
                (events[$0].takesWholeDays ? 0 : 1, events[$0].start, $0) < (events[$1].takesWholeDays ? 0 : 1, events[$1].start, $1)
            }
            return Day(
                date: day, events: indices,
                marks: indices.map { index in
                    let event = events[index]
                    if event.takesWholeDays { return Mark(index: index, start: 0, end: 1) }
                    let start = place(event.start, in: day)
                    return Mark(index: index, start: start, end: max(place(event.end, in: day), start))
                },
                now: day == today ? place(now, in: day) : nil, isToday: day == today, isPast: day < today
            )
        }
    }

    /// Events by day. What takes whole days is on every one of them. When that would be a long list of days with nothing
    /// else, it is only on those that are there anyway and on today.
    private static func groups(of events: [NEvent], today: Date, _ calendar: Calendar) -> [Date: [Int]] {
        var groups = Dictionary(grouping: events.indices) { calendar.startOfDay(for: events[$0].start) }
        let stretches = events.indices.filter { events[$0].takesWholeDays }.map { index in
            let first = calendar.startOfDay(for: events[index].start)
            // The end is the first midnight after it.
            return (index: index, first: first, last: max(calendar.startOfDay(for: events[index].end.addingTimeInterval(-1)), first))
        }
        guard let first = groups.keys.min(), let last = groups.keys.max(), let end = stretches.map(\.last).max() else { return groups }

        let distance = calendar.dateComponents([.day], from: first, to: max(last, end)).day ?? 0
        let isShort = distance < 10
        let days = isShort
            ? Set((0...max(distance, 0)).compactMap { calendar.date(byAdding: .day, value: $0, to: first) })
            : Set(groups.keys).union(stretches.contains { $0.first <= today && today <= $0.last } ? [today] : [])
        for stretch in stretches {
            for day in days where stretch.first < day && day <= stretch.last { groups[day, default: []].append(stretch.index) }
        }
        guard !isShort else { return groups }
        // The day in March on which a leave began says nothing about this week.
        return groups.filter { day, indices in
            day == today || indices.contains { index in !groups.contains { $0.key > day && $0.value.contains(index) } }
        }
    }

    /// The days with something, and the empty ones between them: a free Friday is news, a free Sunday is not.
    private func dates(from first: Date, to last: Date, busy: Set<Date>, _ calendar: Calendar) -> [Date] {
        let distance = calendar.dateComponents([.day], from: first, to: last).day ?? 0
        guard distance < 10 else { return busy.sorted() }
        let all = (0...distance).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
            .filter { busy.contains($0) || !calendar.isDateInWeekend($0) }
        return all.count > 7 ? busy.sorted() : all
    }
}
