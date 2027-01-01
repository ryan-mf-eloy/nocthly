import Foundation

/// The same meeting seen from more than one account.
enum EventJoin {
    /// Each meeting once, in the order of time.
    static func joined(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var kept: [CalendarEvent] = [], places: [Key: Int] = [:]
        for event in events {
            let keys = keys(of: event)
            if let place = keys.lazy.compactMap({ places[$0] }).first(where: { isSame(kept[$0], event) }) {
                kept[place] = merged(kept[place], event)
                for key in keys where places[key] == nil { places[key] = place }
            } else {
                for key in keys where places[key] == nil { places[key] = kept.count }
                kept.append(event)
            }
        }
        return kept.sorted { ($0.start, $0.end, $0.title, $0.id) < ($1.start, $1.end, $1.title, $1.id) }
    }

    private enum Key: Hashable {
        /// Every occurrence of a series has the same identifier.
        case uid(String, Date)
        /// Google gives every copy of an event the same one.
        case id(String)
        case looks(title: String, start: Date, end: Date, link: String?)
    }

    private static func keys(of event: CalendarEvent) -> [Key] {
        let looks = Key.looks(
            title: event.title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " "),
            start: event.start, end: event.end, link: event.joinURL.map { ($0.host() ?? "") + $0.path() }
        )
        return (event.uid.map { [.uid(normalized($0), event.start)] } ?? []) + [.id(event.id), looks]
    }

    /// Two events of one calendar are two events, whatever they look like.
    private static func isSame(_ one: CalendarEvent, _ other: CalendarEvent) -> Bool {
        if one.id == other.id { return true }
        guard let calendar = one.calendarID else { return true }
        if calendar == other.calendarID { return false }
        // Two people of one account who are busy at the same time look alike. The same meeting would have the same name there.
        if let account = one.accountID, account == other.accountID, one.isShared == true || other.isShared == true {
            return one.uid != nil && one.uid.map(normalized) == other.uid.map(normalized)
        }
        return true
    }

    /// The copy that can be answered counts, with what only the other one knows.
    private static func merged(_ one: CalendarEvent, _ other: CalendarEvent) -> CalendarEvent {
        var (event, rest) = weight(of: one.reply) < weight(of: other.reply) ? (other, one) : (one, other)
        event.joinURL = event.joinURL ?? rest.joinURL
        event.location = event.location ?? rest.location
        event.uid = event.uid ?? rest.uid
        if event.attendees.isEmpty { event.attendees = rest.attendees }
        if event.reply != nil {
            event.awaitsReply = nil
        } else if event.awaitsReply == nil, rest.awaitsReply != nil {
            (event.awaitsReply, event.url) = (rest.awaitsReply, rest.url)
        }
        event.url = event.url ?? rest.url
        // One of the copies is the person's own.
        if event.isShared == true, rest.isShared != true {
            (event.calendarName, event.calendarID, event.colorHex, event.isShared) = (rest.calendarName, rest.calendarID, rest.colorHex, nil)
        }
        return event
    }

    /// Whoever goes with one account and not with the other goes.
    private static func weight(of reply: EventReply?) -> Int {
        switch reply {
        case nil: 0
        case .declined: 1
        case .pending: 2
        case .accepted, .tentative: 3
        }
    }

    /// Exchange writes the day of an occurrence inside the identifier of its series (MS-OXOCAL 2.2.1.27), and macOS adds
    /// the one that was moved at the end.
    static func normalized(_ uid: String) -> String {
        let uid = uid.components(separatedBy: "/RID=")[0].trimmingCharacters(in: .whitespaces)
        let exchange = "040000008200E00074C5B7101A82E008"
        guard uid.count >= 40, uid.prefix(32).uppercased() == exchange else { return uid }
        return exchange + "00000000" + uid.dropFirst(40).uppercased()
    }
}
