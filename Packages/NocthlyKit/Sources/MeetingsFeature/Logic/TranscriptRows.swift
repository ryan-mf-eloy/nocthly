import Foundation
import NocthlyCore

nonisolated enum TranscriptSpeaker: Hashable, Sendable {
    case me
    case named(String)
    case others

    init(_ segment: TranscriptSegment) { self.init(source: segment.source, name: segment.speaker) }

    init(source: AudioSource, name: String?) {
        switch source {
        case .me: self = .me
        case .others:
            let name = name?.trimmingCharacters(in: .whitespaces) ?? ""
            self = name.isEmpty ? .others : .named(name)
        }
    }

    var title: String {
        switch self {
        case .me: L("Você", "You")
        case .named(let name): name
        case .others: L("Participantes", "Others")
        }
    }
}

/// One line of the transcript: something said, or an image of the screen.
nonisolated struct TranscriptRow: Hashable, Identifiable, Sendable {
    enum Content: Hashable, Sendable {
        case speech(TranscriptSegment)
        case shot(MeetingShot)
    }

    var id: UUID
    var content: Content
    var time: TimeInterval
    /// Somebody else starts talking here, so the name and the minute are shown.
    var startsTurn: Bool

    var speaker: TranscriptSpeaker? {
        if case .speech(let segment) = content { TranscriptSpeaker(segment) } else { nil }
    }

    /// A pause this long starts a new turn, even for the same person.
    static let longPause: TimeInterval = 45
    /// Somebody who talks for longer than this gets a new minute.
    static let longTurn: TimeInterval = 150

    /// Puts speech and images in the order they happened. An image belongs to whoever is speaking, so it does not
    /// start a turn.
    static func build(segments: [TranscriptSegment], shots: [MeetingShot]) -> [TranscriptRow] {
        var rows: [TranscriptRow] = []
        rows.reserveCapacity(segments.count + shots.count)
        var speaker: TranscriptSpeaker?
        var turnStart: TimeInterval = 0
        var lastEnd: TimeInterval = 0
        var shots = shots.sorted { $0.time < $1.time }[...]

        func addShots(until time: TimeInterval) {
            while let shot = shots.first, shot.time <= time {
                shots.removeFirst()
                rows.append(TranscriptRow(id: shot.id, content: .shot(shot), time: shot.time, startsTurn: false))
            }
        }

        for segment in segments.sorted(by: { $0.start < $1.start }) {
            addShots(until: segment.start)
            let current = TranscriptSpeaker(segment)
            let startsTurn = current != speaker || segment.start - lastEnd > longPause || segment.start - turnStart > longTurn
            if startsTurn { turnStart = segment.start }
            rows.append(TranscriptRow(id: segment.id, content: .speech(segment), time: segment.start, startsTurn: startsTurn))
            speaker = current
            lastEnd = segment.end
        }
        addShots(until: .infinity)
        return rows
    }

    /// Who spoke besides the person, in the order they first did.
    static func voices(in rows: [TranscriptRow]) -> [String] {
        var seen: Set<TranscriptSpeaker> = [.me]
        return rows.compactMap { row in
            guard let speaker = row.speaker, seen.insert(speaker).inserted else { return nil }
            return speaker.title
        }
    }

    /// The row that was on at a given moment.
    static func row(at time: TimeInterval, in rows: [TranscriptRow]) -> TranscriptRow? {
        // Citations have whole seconds and the transcript does not.
        rows.last { $0.time < time + 1 } ?? rows.first
    }
}

/// Where the transcript has to go. The counter makes asking for the same place twice count twice.
nonisolated struct TranscriptDestination: Hashable, Sendable {
    let rowID: UUID
    let count: Int

    init(_ rowID: UUID, after last: TranscriptDestination?) {
        self.rowID = rowID
        count = (last?.count ?? 0) + 1
    }
}

/// Decides whether the transcript follows what is being said: only while the person is at the bottom.
nonisolated struct FollowTracker: Hashable, Sendable {
    struct Extent: Hashable, Sendable {
        var offset: CGFloat
        var content: CGFloat
        var container: CGFloat
        var distanceToEnd: CGFloat { content - container - offset }
    }

    /// Close enough to the end to count as being there.
    static let tolerance: CGFloat = 28

    private(set) var isFollowing = true

    mutating func moved(from old: Extent, to new: Extent, isAnimating: Bool) {
        guard new.container > 0 else { return }
        if new.distanceToEnd <= Self.tolerance {
            isFollowing = true
        } else if !isAnimating, new.content == old.content, new.container == old.container, new.offset < old.offset {
            // Only the person moves up; new text makes the content longer and leaves the offset alone.
            isFollowing = false
        }
    }

    mutating func follow() { isFollowing = true }
    /// Somewhere else was asked for, such as a cited minute.
    mutating func stop() { isFollowing = false }
}
