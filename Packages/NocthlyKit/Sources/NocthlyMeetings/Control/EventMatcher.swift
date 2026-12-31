import Foundation
import NocthlyCore

/// Finds the calendar event a call belongs to.
enum EventMatcher {
    /// How long before its start an event may already be the call, and how long after its end it may still be.
    static let early: TimeInterval = 15 * 60
    static let late: TimeInterval = 30 * 60

    static func event(for call: DetectedMeeting?, in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        let candidates = events.filter {
            !$0.isAllDay && $0.start.addingTimeInterval(-early) <= now && $0.end.addingTimeInterval(late) >= now
        }
        let scored = candidates.compactMap { event -> (event: CalendarEvent, score: Int, distance: TimeInterval)? in
            var score = 0
            if let title = call?.title, ContentWords(title).similarity(to: ContentWords(event.title)) >= 0.5 { score += 4 }
            if let url = event.joinURL { score += 1 + (isLink(url, for: call) ? 2 : 0) }
            if !event.attendees.isEmpty { score += 1 }
            // A block such as "Focus time" is not a meeting.
            guard score > 0 else { return nil }
            if event.start.addingTimeInterval(-300) <= now, event.end >= now { score += 2 }
            return (event, score, abs(event.start.timeIntervalSince(now)))
        }
        return scored.max { $0.score == $1.score ? $0.distance > $1.distance : $0.score < $1.score }?.event
    }

    /// Whether an event is the one of this call, and not only at the same time: its link leads where the call is, or both have
    /// the same name.
    static func isCertain(_ event: CalendarEvent, for call: DetectedMeeting) -> Bool {
        if let title = call.title, ContentWords(title).similarity(to: ContentWords(event.title)) >= 0.5 { return true }
        return event.joinURL.map { isLink($0, for: call) } ?? false
    }

    private static func isLink(_ url: URL, for call: DetectedMeeting?) -> Bool {
        guard let call, let host = url.host()?.lowercased() else { return false }
        let hosts: [(apps: [String], host: String)] = [
            (["us.zoom.xos"], "zoom"), (["com.microsoft.teams", "com.microsoft.teams2"], "teams"),
            (["com.apple.FaceTime"], "facetime"), (["Cisco-Systems.Spark", "com.cisco.webexmeetingsapp"], "webex"),
            (["com.hnc.Discord"], "discord"), (["com.tinyspeck.slackmacgap"], "slack"),
        ]
        if let match = hosts.first(where: { $0.apps.contains(call.bundleID) }) { return host.contains(match.host) }
        // A browser takes any of them, unless the detector could read which one it is.
        if call.isInBrowser, let service = MeetingLink.service(of: url) { return service == call.appName || !MeetingLink.isService(call.appName) }
        // Google Meet has no app of its own.
        return host == "meet.google.com"
    }
}
