import Foundation

public struct CalendarEvent: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarName: String
    /// "#RRGGBB"
    public var colorHex: String
    public var attendees: [String]
    public var joinURL: URL?
    public var location: String?
    /// The event in its calendar.
    public var url: URL?
    /// What the calendars of every account call it, so that the same meeting is only shown once.
    public var uid: String?
    /// `CalendarAccount.id` and `CalendarAccount.Item.id`.
    public var accountID: String?
    public var calendarID: String?
    /// The person's own answer. `nil` when there is nothing to answer, or no way to do it from here.
    public var reply: EventReply?
    /// What can be done to it from a widget.
    public var actions: [WidgetAction]?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarName: String = "",
        colorHex: String = "#7C7CFF", attendees: [String] = [], joinURL: URL? = nil, location: String? = nil, url: URL? = nil,
        uid: String? = nil, accountID: String? = nil, calendarID: String? = nil, reply: EventReply? = nil, actions: [WidgetAction]? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarName = calendarName
        self.colorHex = colorHex
        self.attendees = attendees
        self.joinURL = joinURL
        self.location = location
        self.url = url
        self.uid = uid
        self.accountID = accountID
        self.calendarID = calendarID
        self.reply = reply
        self.actions = actions
    }
}

public protocol CalendarService: Sendable {
    /// Without the calendars that the person hid, and each meeting once.
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent]
    func changes() -> AsyncStream<Void>
    func addReminder(title: String, notes: String?, due: Date?) async throws
    func accounts() async -> [CalendarAccount]
    /// Answers an invitation whose `reply` is not `nil`.
    func reply(_ reply: EventReply, to event: CalendarEvent) async throws
}

extension CalendarService {
    public func accounts() async -> [CalendarAccount] { [] }
    public func reply(_ reply: EventReply, to event: CalendarEvent) async throws { throw CocoaError(.featureUnsupported) }
}
