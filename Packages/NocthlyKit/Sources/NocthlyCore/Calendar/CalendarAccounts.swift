import Foundation

/// What the person answered to an invitation.
public enum EventReply: String, Codable, CaseIterable, Sendable { case pending, accepted, declined, tentative }

/// Where events come from: an account of this Mac, or one that was signed in to here.
public struct CalendarAccount: Codable, Hashable, Identifiable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        /// The same on every launch, and never that of a calendar of another account. Kept in `AppSettings.Calendars.hidden`.
        public var id: String
        public var name: String
        /// "#RRGGBB"
        public var colorHex: String
        /// Why its events are not coming while those of the others are. It can be shown.
        public var problem: String?
        /// Whoever shares it only lets the person know when they are busy.
        public var showsOnlyBusy: Bool?
        /// The person gave its address here, and can take it away.
        public var isAdded: Bool?
        public init(id: String, name: String, colorHex: String, problem: String? = nil, showsOnlyBusy: Bool? = nil, isAdded: Bool? = nil) {
            self.id = id
            self.name = name
            self.colorHex = colorHex
            self.problem = problem
            self.showsOnlyBusy = showsOnlyBusy
            self.isAdded = isAdded
        }
    }

    public enum Route: String, Codable, Sendable {
        /// Kept by macOS, in Internet Accounts.
        case mac
        case google, outlook
    }

    public var id: String
    public var route: Route
    /// "google-calendar", "outlook" or "icloud", for its mark.
    public var serviceID: String?
    /// The address, or what macOS calls the account.
    public var name: String
    public var calendars: [Item]
    /// Why its events are not coming, when they are not. It can be shown.
    public var problem: String?

    public init(id: String, route: Route, serviceID: String? = nil, name: String, calendars: [Item] = [], problem: String? = nil) {
        self.id = id
        self.route = route
        self.serviceID = serviceID
        self.name = name
        self.calendars = calendars
        self.problem = problem
    }
}
