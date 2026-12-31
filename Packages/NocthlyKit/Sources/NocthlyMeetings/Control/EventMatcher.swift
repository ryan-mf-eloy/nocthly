import Foundation
import NocthlyCore

/// Finds the calendar event a call belongs to. The rule is in `docs/specs/07-reunioes.md`.
///
/// Each event gets points for what it has in common with the call. Too few, or as many as another one, and the call belongs
/// to none: a wrong event would give the meeting a name and people that are not its own.
enum EventMatcher {
    /// How long before its start an event may already be the call, and how long after its end it may still be.
    static let early: TimeInterval = 15 * 60
    static let late: TimeInterval = 30 * 60
    /// Around its start, when most calls begin.
    private static let punctual: TimeInterval = 10 * 60
    private static let enough = 3

    static func event(for call: DetectedMeeting?, in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        let ranked = events.compactMap { event in score(event, for: call, at: now).map { (event: event, score: $0) } }
            .filter { $0.score >= enough }.sorted { $0.score > $1.score }
        guard let first = ranked.first else { return nil }
        return ranked.count > 1 && ranked[1].score == first.score ? nil : first.event
    }

    /// - Returns: `nil` when it cannot be this call.
    static func score(_ event: CalendarEvent, for call: DetectedMeeting?, at now: Date) -> Int? {
        guard !event.isAllDay, event.reply != .declined,
              event.start.addingTimeInterval(-early) <= now, event.end.addingTimeInterval(late) >= now
        else { return nil }
        var score = 0
        let sameName = hasSameName(event, as: call)
        if sameName { score += 6 }
        if let url = event.joinURL {
            switch leads(url, to: call) {
            case true?: score += 3
            case nil: score += 1
            // It happens somewhere else.
            case false?: guard sameName else { return nil }
            }
        }
        // People who meet in a room are not in this call.
        if !event.attendees.isEmpty, call == nil || event.joinURL != nil || (event.location ?? "").isEmpty { score += 1 }
        // A block such as "Focus time" is not a meeting.
        guard score > 0 else { return nil }
        if event.reply == .accepted { score += 1 }
        if event.start.addingTimeInterval(-300) <= now, event.end >= now { score += 2 }
        if abs(event.start.timeIntervalSince(now)) <= punctual { score += 1 }
        return score
    }

    /// Whether an event is the one of this call, and not only at the same time: its link leads where the call is, or both have
    /// the same name.
    static func isCertain(_ event: CalendarEvent, for call: DetectedMeeting) -> Bool {
        hasSameName(event, as: call) || event.joinURL.map { leads($0, to: call) == true } ?? false
    }

    private static func hasSameName(_ event: CalendarEvent, as call: DetectedMeeting?) -> Bool {
        call?.title.map { ContentWords($0).similarity(to: ContentWords(event.title)) >= 0.5 } ?? false
    }

    /// `nil` when nobody can tell: there is no call yet, or nobody knows whose page or whose link it is.
    private static func leads(_ url: URL, to call: DetectedMeeting?) -> Bool? {
        guard let call, let service = MeetingLink.service(of: url) else { return nil }
        if let known = apps.first(where: { $0.ids.contains(call.bundleID) })?.service { return service == known }
        if MeetingLink.isService(call.appName) { return service == call.appName }
        // Any of them opens in a browser.
        return call.isInBrowser ? true : nil
    }

    private static let apps: [(ids: [String], service: String)] = [
        (["us.zoom.xos"], "Zoom"), (["com.microsoft.teams", "com.microsoft.teams2"], "Microsoft Teams"), (["com.apple.FaceTime"], "FaceTime"),
        (["Cisco-Systems.Spark", "com.cisco.webexmeetingsapp"], "Webex"), (["com.hnc.Discord"], "Discord"),
        (["com.tinyspeck.slackmacgap"], "Slack"),
    ]
}
