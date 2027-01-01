import Foundation
import NocthlyCore

/// The calendar as Home sees it.
nonisolated enum HomeAgenda: Equatable, Sendable {
    case loading
    /// `canAsk` is false once the person said no: only System Settings can change it.
    case needsPermission(canAsk: Bool)
    case failed
    case events([CalendarEvent])

    /// How far ahead Home looks.
    static let horizon: TimeInterval = 48 * 3600
    /// After this long, someone who is not in a meeting is probably not going to it.
    static let lateness: TimeInterval = 15 * 60

    /// The event that matters now: the one that just started, or the next one. What somebody shares
    /// only when there is nothing of the person.
    static func next(in events: [CalendarEvent], now: Date) -> CalendarEvent? {
        let all = events
            .filter { !$0.isAllDay && $0.end > now }
            .sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        let own = all.filter { $0.isShared != true }, open = own.isEmpty ? all : own
        let upcoming = open.first { $0.start > now }
        guard let running = open.last(where: { $0.start <= now }) else { return upcoming }
        let justStarted = now.timeIntervalSince(running.start) <= lateness
        let isNextClose = upcoming.map { $0.start.timeIntervalSince(now) <= 30 * 60 } ?? false
        return justStarted || !isNextClose ? running : upcoming
    }
}
