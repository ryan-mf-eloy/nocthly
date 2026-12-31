import Foundation
import NocthlyCore

/// Announces a call after it lasted a moment and its end after it stayed away for longer.
struct CallDebouncer: Sendable {
    static let startDelay: TimeInterval = 2
    static let endDelay: TimeInterval = 6

    enum Change: Equatable, Sendable { case started(DetectedMeeting), ended }

    private(set) var current: DetectedMeeting?
    private var candidate: (meeting: DetectedMeeting, since: TimeInterval)?
    private var missingSince: TimeInterval?

    /// Changes in order: the end of one call and the start of the next can come together.
    mutating func update(_ found: DetectedMeeting?, at time: TimeInterval) -> [Change] {
        var changes: [Change] = []

        if let current {
            if found?.bundleID == current.bundleID {
                missingSince = nil
                candidate = nil
                return []
            }
            let since = missingSince ?? time
            missingSince = since
            if time - since >= Self.endDelay {
                self.current = nil
                missingSince = nil
                changes.append(.ended)
            }
        }

        guard let found else {
            candidate = nil
            return changes
        }
        let since = candidate?.meeting.bundleID == found.bundleID ? candidate?.since ?? time : time
        candidate = (found, since)
        if current == nil, time - since >= Self.startDelay {
            current = found
            candidate = nil
            changes.append(.started(found))
        }
        return changes
    }

    /// Whether a call is running, or may be about to.
    var isFollowing: Bool { current != nil || candidate != nil }

    /// Seconds until something could change without new information; `nil` when nothing is pending.
    func nextDeadline(after time: TimeInterval) -> TimeInterval? {
        var deadlines: [TimeInterval] = []
        if let missingSince { deadlines.append(missingSince + Self.endDelay) }
        if current == nil, let candidate { deadlines.append(candidate.since + Self.startDelay) }
        return deadlines.min().map { max(0, $0 - time) }
    }
}
