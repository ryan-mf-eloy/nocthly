import Foundation

/// The accounts of the Mac in words for a person. macOS only says how it talks to each one.
public enum MacCalendars {
    /// What EventKit calls a source.
    public struct Source: Hashable, Sendable {
        public enum Kind: Hashable, Sendable { case local, exchange, calDAV, subscribed, birthdays }

        public var id: String
        public var title: String
        public var kind: Kind
        public var calendars: [CalendarAccount.Item]

        public init(id: String, title: String, kind: Kind, calendars: [CalendarAccount.Item]) {
            self.id = id
            self.title = title
            self.kind = kind
            self.calendars = calendars
        }
    }

    /// The `accountID` of what belongs to no account.
    public static let localID = "mac.local"

    public static func accountID(of id: String, kind: Source.Kind) -> String {
        switch kind {
        case .local, .subscribed, .birthdays: localID
        case .exchange, .calDAV: "mac.\(id)"
        }
    }

    /// Accounts first, and then what is only on this Mac.
    public static func accounts(_ sources: [Source]) -> [CalendarAccount] {
        var accounts: [CalendarAccount] = [], local: [CalendarAccount.Item] = []
        for source in sources where !source.calendars.isEmpty {
            let id = accountID(of: source.id, kind: source.kind), calendars = source.calendars.sorted(by: isBefore)
            guard id != localID else {
                local += calendars
                continue
            }
            accounts.append(CalendarAccount(id: id, route: .mac, serviceID: service(of: source), name: name(of: source), calendars: calendars))
        }
        accounts.sort { ($0.serviceID ?? "~", $0.name, $0.id) < ($1.serviceID ?? "~", $1.name, $1.id) }
        guard !local.isEmpty else { return accounts }
        return accounts + [CalendarAccount(id: localID, route: .mac, name: L("Neste Mac", "On this Mac"), calendars: local)]
    }

    private static func isBefore(_ one: CalendarAccount.Item, _ other: CalendarAccount.Item) -> Bool {
        one.name.localizedStandardCompare(other.name) == .orderedAscending
    }

    /// Google and iCloud both speak CalDAV, and only their names tell them apart. The main calendar of a Google account is
    /// called like its address.
    private static func service(of source: Source) -> String? {
        let title = source.title.lowercased()
        if source.kind == .exchange { return "outlook" }
        if title.contains("icloud") { return "icloud" }
        let isGoogle = title.contains("google") || title.contains("gmail") || address(in: source) != nil
        return isGoogle ? "google-calendar" : nil
    }

    private static func name(of source: Source) -> String {
        if isAddress(source.title) { return source.title }
        if source.kind == .calDAV, let address = address(in: source) { return address }
        return source.title.isEmpty ? L("Conta do Mac", "Account of the Mac") : source.title
    }

    private static func address(in source: Source) -> String? {
        source.calendars.map(\.name).first { isAddress($0) && !$0.lowercased().contains("calendar.google.com") }
    }

    static func isAddress(_ text: String) -> Bool { text.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil }
}
