import Foundation

/// What the app keeps of an event of the calendar.
public struct EventTrail: Hashable, Sendable {
    /// The one that was transcribed.
    public var meeting: Meeting?
    /// Those of the same series before it, most recent first.
    public var earlier: [Meeting]
    /// Written meanwhile, apart from the one the meeting left.
    public var notes: [Note]

    public init(meeting: Meeting? = nil, earlier: [Meeting] = [], notes: [Note] = []) {
        self.meeting = meeting
        self.earlier = earlier
        self.notes = notes
    }

    public var isEmpty: Bool { meeting == nil && earlier.isEmpty && notes.isEmpty }
}

extension AppServices {
    public func trail(of event: CalendarEvent) async -> EventTrail {
        let series = (try? await meetings.meetings(inSeries: LinkedEvent.series(of: event.id), limit: 6)) ?? []
        let notes = (try? await notes.notes(in: nil)) ?? []
        return EventTrail(
            meeting: series.first { $0.event?.id == event.id },
            earlier: Array(series.filter { $0.event?.id != event.id && $0.startedAt < event.start }.prefix(4)),
            notes: Array(notes.filter { $0.event?.id == event.id }.prefix(4))
        )
    }
}
