import Foundation
import NocthlyCore

/// Something in a day, as plain values, for `NEventLine` and `NDayLines`.
public nonisolated struct NEvent: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case event
        /// A stretch with nothing in it.
        case free
        /// Not in the calendar yet.
        case proposed
    }

    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// "#RRGGBB"
    public var colorHex: String
    public var people: [String]
    public var place: String?
    public var calendar: String?
    /// The call to join.
    public var joinURL: URL?
    /// The event in its calendar.
    public var url: URL?
    public var kind: Kind

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, colorHex: String = "#A79BFF",
        people: [String] = [], place: String? = nil, calendar: String? = nil, joinURL: URL? = nil, url: URL? = nil,
        kind: Kind = .event
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = max(end, start)
        self.isAllDay = isAllDay
        self.colorHex = colorHex
        self.people = people
        self.place = place
        self.calendar = calendar
        self.joinURL = joinURL
        self.url = url
        self.kind = kind
    }

    public init(_ event: CalendarEvent) {
        // An address for the call is not a place.
        let place = event.location.flatMap { text in
            text.contains("://") || text.allSatisfy(\.isWhitespace) ? nil : text
        }
        self.init(
            id: event.id, title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay,
            colorHex: event.colorHex, people: event.attendees, place: place,
            calendar: event.calendarName.isEmpty ? nil : event.calendarName, joinURL: event.joinURL, url: event.url
        )
    }

    /// A trip from Monday to Wednesday is not at an hour of any of them.
    var takesWholeDays: Bool { isAllDay || end.timeIntervalSince(start) >= 86_400 }

    /// Time that nobody has asked for yet.
    public static func free(_ interval: DateInterval) -> NEvent {
        NEvent(
            id: "free-\(interval.start.timeIntervalSince1970)", title: L("Livre", "Free"), start: interval.start,
            end: interval.end, colorHex: "#FFFFFF", kind: .free
        )
    }
}

/// The colours of an event, from the one colour of its calendar.
/// The colour of a calendar, in the tones that can be read.
public nonisolated struct EventPaint: Hashable, Sendable {
    /// Behind the next event.
    public var solid: NColorValue
    /// Text on `solid`.
    public var ink: NColorValue
    /// On black, for the others.
    public var tint: NColorValue

    public init(hex: String) {
        let color = NColorValue(hex: hex)?.withOpacity(1) ?? NTheme.Palette.accent
        ink = NColorValue(white: 0).mixed(with: color, by: 0.13)
        let ink = ink
        solid = (0...20).lazy.map { color.mixed(with: NColorValue(white: 1), by: Double($0) / 20) }
            .first { ink.contrast(on: $0) >= 6 } ?? NColorValue(white: 1)
        tint = color.readable()
    }
}
