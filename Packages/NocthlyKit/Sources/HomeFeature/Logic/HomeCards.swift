import Foundation
import NocthlyCore

/// What goes in the middle row, most urgent first.
nonisolated enum HomeCard: Equatable, Identifiable, Sendable {
    case approval(ApprovalRequest, conversation: UUID?)
    case meeting(LiveMeeting)
    case recording(since: Date)
    case working(conversation: UUID, label: String)
    case event(CalendarEvent)
    case agenda(HomeAgenda)

    /// More would not fit without cutting their text.
    static let limit = 2

    var id: String {
        switch self {
        case .approval: "approval"
        case .meeting: "meeting"
        case .recording: "recording"
        case .working: "working"
        case .event(let event): "event-\(event.id)"
        case .agenda: "agenda"
        }
    }

    static func cards(
        approval: ApprovalRequest?, live: LiveMeeting?, recordingSince: Date?, activities: [LiveActivity],
        agenda: HomeAgenda, now: Date
    ) -> [HomeCard] {
        var cards: [HomeCard] = []
        let working = activities.lazy.compactMap { activity -> (id: UUID, label: String)? in
            if case .agentWorking(let id, let label) = activity { (id, label) } else { nil }
        }.first
        if let approval { cards.append(.approval(approval, conversation: working?.id)) }
        if let live { cards.append(.meeting(live)) }
        if let recordingSince { cards.append(.recording(since: recordingSince)) }
        if approval == nil, let working { cards.append(.working(conversation: working.id, label: working.label)) }

        if case .events(let events) = agenda,
           let next = HomeAgenda.next(in: events, now: now, assisted: live?.record.meeting.calendarEventID) {
            cards.append(.event(next))
        } else if cards.isEmpty {
            cards.append(.agenda(agenda))
        }
        return Array(cards.prefix(limit))
    }
}
