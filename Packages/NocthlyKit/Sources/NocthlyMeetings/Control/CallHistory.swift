import Foundation
import NocthlyCore

/// The calls of the last hour, to know one that drops and comes back from another meeting.
///
/// Little is known of a call: always its app, its name only when the person allowed Screen Recording, and its event only
/// when the calendar has one that fits. So what is known decides, and what is missing is given the benefit of the doubt.
struct CallHistory: Sendable {
    /// After this long without it, a call of the same app is another one.
    static let memory: TimeInterval = 60 * 60

    private struct Known {
        var app: String
        /// Folded. Empty when it is not known.
        var title: String
        var event: String?
        var lastSeen: Date
        var isHere = true
    }

    private var calls: [Known] = []

    /// Call it when a call starts.
    /// - Returns: whether it was here before.
    mutating func arrive(_ call: DetectedMeeting, event: CalendarEvent?, at now: Date) -> Bool {
        leave(at: now)
        calls.removeAll { now.timeIntervalSince($0.lastSeen) > Self.memory }
        let title = Self.fold(call.title)
        guard let index = calls.lastIndex(where: { Self.isSame($0, app: call.bundleID, title: title, event: event?.id) }) else {
            calls.append(Known(app: call.bundleID, title: title, event: event?.id, lastSeen: now))
            return false
        }
        // What this time told goes with what was known.
        var known = calls.remove(at: index)
        known.app = call.bundleID
        if !title.isEmpty { known.title = title }
        known.event = event?.id ?? known.event
        known.lastSeen = now
        known.isHere = true
        calls.append(known)
        return true
    }

    /// The calendar said it later than the call was told of.
    mutating func learn(_ event: CalendarEvent, of call: DetectedMeeting) {
        guard let index = calls.lastIndex(where: { $0.app == call.bundleID }), calls[index].event == nil else { return }
        calls[index].event = event.id
    }

    /// Call it when the call ends, or is no longer watched. However long it was, the silence starts here.
    mutating func leave(at now: Date) {
        for index in calls.indices where calls[index].isHere {
            calls[index].isHere = false
            calls[index].lastSeen = now
        }
    }

    private static func isSame(_ known: Known, app: String, title: String, event: String?) -> Bool {
        // Also from the browser to the app, and with whatever window was in front.
        if let event, event == known.event { return true }
        guard app == known.app else { return false }
        if !title.isEmpty, !known.title.isEmpty { return title == known.title }
        // Without names, the event of another meeting is what tells it from the one before.
        return event == nil
    }

    static func fold(_ title: String?) -> String { SpeechText.fold(SpeechText.tidy(title ?? "")) }
}
