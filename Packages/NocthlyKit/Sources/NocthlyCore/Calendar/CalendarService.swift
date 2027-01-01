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
    /// An invitation that waits for an answer that only its own calendar can take. `url` leads there.
    public var awaitsReply: Bool?
    /// Read in a calendar that somebody shares, and not in one of the person: theirs to see, and not to be reminded of.
    public var isShared: Bool?
    /// What can be done to it from a widget.
    public var actions: [WidgetAction]?

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarName: String = "",
        colorHex: String = "#7C7CFF", attendees: [String] = [], joinURL: URL? = nil, location: String? = nil, url: URL? = nil,
        uid: String? = nil, accountID: String? = nil, calendarID: String? = nil, reply: EventReply? = nil, awaitsReply: Bool? = nil,
        isShared: Bool? = nil, actions: [WidgetAction]? = nil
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
        self.awaitsReply = awaitsReply
        self.isShared = isShared
        self.actions = actions
    }
}

extension CalendarEvent {
    /// Somebody asks whether the person goes. It may be answered already.
    public var isInvitation: Bool { reply != nil || awaitsReply == true }
    /// Nobody said yet whether the person goes.
    public var isUnanswered: Bool { reply == .pending || awaitsReply == true }
}

/// An event that is about to be made.
public struct CalendarDraft: Hashable, Sendable {
    public var title: String
    public var start: Date
    /// For whole days, the midnight after the last one.
    public var end: Date
    public var isAllDay: Bool
    /// Addresses. Each one gets an invitation.
    public var guests: [String]
    public var location: String?
    public var notes: String?
    /// Asks the service for a call of its own.
    public var wantsCall: Bool

    public init(
        title: String, start: Date, end: Date, isAllDay: Bool = false, guests: [String] = [], location: String? = nil,
        notes: String? = nil, wantsCall: Bool = false
    ) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.guests = guests
        self.location = location
        self.notes = notes
        self.wantsCall = wantsCall
    }
}

public protocol CalendarService: Sendable {
    /// Without the calendars that the person hid, and each meeting once. A slow account does not hold the others:
    /// `changes()` tells when its events are here.
    func events(from start: Date, to end: Date) async throws -> [CalendarEvent]
    /// For who asks only once, and would take what is missing for free time.
    /// - Parameter patience: how long a slow account may take.
    func events(from start: Date, to end: Date, patience: Duration) async throws -> [CalendarEvent]
    func changes() -> AsyncStream<Void>
    func addReminder(title: String, notes: String?, due: Date?) async throws
    func accounts() async -> [CalendarAccount]
    /// Looks for what is new, when the person is about to see it. `changes()` tells what it found.
    func refresh() async
    /// The same for the accounts of the Mac alone, which costs no requests and can be done often.
    func refreshMac() async
    /// Whether an account was signed in to here. Then there is an agenda without the permission of the Mac.
    func hasOwnAccounts() async -> Bool
    /// The person signed in to it again: what went wrong before says nothing any more.
    func forgetProblem(of accountID: String) async
    /// Answers an invitation whose `reply` is not `nil`.
    func reply(_ reply: EventReply, to event: CalendarEvent) async throws
    /// Makes an event once. A failure does not say that nothing was made when it is `CalendarFailure.unconfirmed`.
    /// - Parameter place: the name of a calendar, or of an account. `nil` leaves it to the app.
    func create(_ draft: CalendarDraft, in place: String?) async throws -> CalendarEvent
}

extension CalendarService {
    public func events(from start: Date, to end: Date, patience: Duration) async throws -> [CalendarEvent] {
        try await events(from: start, to: end)
    }
    public func accounts() async -> [CalendarAccount] { [] }
    public func refreshMac() async { await refresh() }
    public func refresh() async {}
    public func hasOwnAccounts() async -> Bool { false }
    public func forgetProblem(of accountID: String) async {}
    public func reply(_ reply: EventReply, to event: CalendarEvent) async throws { throw CocoaError(.featureUnsupported) }
    public func create(_ draft: CalendarDraft, in place: String?) async throws -> CalendarEvent { throw CocoaError(.featureUnsupported) }
}
