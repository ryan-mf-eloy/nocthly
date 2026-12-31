import Foundation
import NocthlyCore

/// The one thing beside the recent ones: what is running now or, when nothing is, what comes next.
nonisolated enum HomeFocus: Equatable, Identifiable, Sendable {
    case approval(ApprovalRequest, conversation: UUID?)
    case meeting(LiveMeeting)
    case recording(since: Date)
    case working(conversation: UUID, label: String)
    case event(CalendarEvent)
    case agenda(HomeAgenda)

    var id: String {
        switch self {
        case .approval: "approval"
        case .meeting: "meeting"
        case .recording: "recording"
        case .working: "working"
        case .event(let event): "event-\(event.id)"
        case .agenda(.loading): "loading"
        case .agenda: "agenda"
        }
    }

    /// Most urgent first: what waits for an answer, then what is being recorded, then what works by itself.
    static func now(
        approval: ApprovalRequest?, live: LiveMeeting?, recordingSince: Date?, activities: [LiveActivity], agenda: HomeAgenda, now: Date
    ) -> HomeFocus {
        let working = activities.lazy.compactMap { activity -> (id: UUID, label: String)? in
            if case .agentWorking(let id, let label) = activity { (id, label) } else { nil }
        }.first
        if let approval { return .approval(approval, conversation: working?.id) }
        if let live { return .meeting(live) }
        if let recordingSince { return .recording(since: recordingSince) }
        if let working { return .working(conversation: working.id, label: working.label) }
        if case .events(let events) = agenda, let next = HomeAgenda.next(in: events, now: now) { return .event(next) }
        return .agenda(agenda)
    }
}
