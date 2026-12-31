import Foundation
import NocthlyCore

/// What Microsoft Graph answers about calendars. https://learn.microsoft.com/graph/api/resources/event
enum MicrosoftEvents {
    struct Calendar: Hashable, Sendable {
        var id: String
        var name: String
        var colorHex: String
        var isMain: Bool
        /// Of whom it is. A shared one can be read, but its invitations are for its owner.
        var owner: String?
    }

    /// What is asked for, and no more.
    static let fields = [
        "id", "subject", "start", "end", "isAllDay", "isCancelled", "isOrganizer", "responseStatus", "attendees", "location", "onlineMeeting",
        "bodyPreview", "webLink", "iCalUId", "seriesMasterId",
    ]

    static func calendars(_ page: JSONValue) -> [Calendar] {
        (page["value"]?.arrayValue ?? []).compactMap { item in
            guard let id = item["id"]?.stringValue, !id.isEmpty else { return nil }
            return Calendar(
                id: id, name: item.text("name") ?? L("Agenda", "Calendar"), colorHex: color(item),
                isMain: item["isDefaultCalendar"]?.boolValue == true, owner: item["owner"]?["address"]?.stringValue?.lowercased()
            )
        }
    }

    /// `hexColor` is empty until the person picks a colour, and `color` is then "auto" or a name.
    private static func color(_ item: JSONValue) -> String {
        if let hex = GenericMapper.color(item["hexColor"]?.stringValue) { return hex }
        return switch item["color"]?.stringValue {
        case "lightGreen": "#33B679"
        case "lightOrange": "#F4511E"
        case "lightGray": "#8A8A8A"
        case "lightYellow": "#F6BF26"
        case "lightTeal": "#1FB6A6"
        case "lightPink": "#E67C9B"
        case "lightBrown": "#A1795C"
        case "lightRed": "#D50000"
        default: "#28A8EA"
        }
    }

    /// - Parameters:
    ///   - timeZone: the one that was asked for, in which the times come.
    ///   - me: the address of the account. Microsoft counts the person among their own guests.
    static func events(
        _ page: JSONValue, in calendar: CalendarAccount.Item, of accountID: String, canReply: Bool, timeZone: TimeZone, me: String
    ) -> [CalendarEvent] {
        (page["value"]?.arrayValue ?? []).compactMap { item in
            guard var event = event(item, timeZone: timeZone, me: me) else { return nil }
            event.calendarName = calendar.name
            event.colorHex = calendar.colorHex
            event.accountID = accountID
            event.calendarID = calendar.id
            if !canReply { event.reply = nil }
            return event
        }
    }

    private static func event(_ item: JSONValue, timeZone: TimeZone, me: String) -> CalendarEvent? {
        let isAllDay = item["isAllDay"]?.boolValue == true
        guard let id = item["id"]?.stringValue, item["isCancelled"]?.boolValue != true,
              let start = date(item["start"], isAllDay: isAllDay, timeZone: timeZone), let end = date(item["end"], isAllDay: isAllDay, timeZone: timeZone)
        else { return nil }
        let isMine = item["isOrganizer"]?.boolValue == true
        let people = (item["attendees"]?.arrayValue ?? []).filter {
            $0["type"]?.stringValue != "resource" && $0["emailAddress"]?["address"]?.stringValue?.lowercased() != me.lowercased()
        }
        let places = [item["location"]?["displayName"]?.stringValue, item["location"]?["locationUri"]?.stringValue]
        return CalendarEvent(
            // The series before the "@", and what is answered after it.
            id: "\(item["seriesMasterId"]?.stringValue ?? id)@\(id)",
            title: item.text("subject").map { String($0.prefix(300)) } ?? L("Sem título", "Untitled"),
            start: start, end: max(end, start), isAllDay: isAllDay,
            attendees: people.prefix(30).compactMap { $0["emailAddress"]?.text("name", "address") },
            joinURL: WebAddress.media(item["onlineMeeting"]?["joinUrl"]) ?? MeetingLink.find(in: places + [item["bodyPreview"]?.stringValue]),
            location: item["location"]?.text("displayName").map { String($0.prefix(200)) }, url: WebAddress.page(item["webLink"]),
            uid: item["iCalUId"]?.stringValue, reply: isMine ? nil : reply(item["responseStatus"]?["response"])
        )
    }

    /// `none` is an event that is not an invitation.
    private static func reply(_ response: JSONValue?) -> EventReply? {
        switch response?.stringValue {
        case "notResponded": .pending
        case "accepted": .accepted
        case "declined": .declined
        case "tentativelyAccepted": .tentative
        default: nil
        }
    }

    /// - Parameters:
    ///   - timeZone: in which the times are written.
    ///   - sending: the name that goes with them, when Microsoft does not know that one.
    ///   - number: the same one twice makes a single event.
    static func body(for draft: CalendarDraft, timeZone: TimeZone, sending: TimeZone? = nil, number: String) -> JSONValue {
        func time(_ date: Date) -> JSONValue {
            // Whole days are midnights in any zone.
            let written = date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().time(includingFractionalSeconds: false))
            return ["dateTime": .string(written), "timeZone": .string(sending == nil ? timeZone.identifier : "UTC")]
        }
        var body: [String: JSONValue] = [
            "subject": .string(draft.title), "start": time(draft.start), "end": time(draft.end), "isAllDay": .bool(draft.isAllDay),
            "transactionId": .string(number),
        ]
        if !draft.guests.isEmpty {
            body["attendees"] = .array(draft.guests.map { ["type": "required", "emailAddress": ["address": .string($0)]] })
        }
        if let location = draft.location { body["location"] = ["displayName": .string(location)] }
        if let notes = draft.notes { body["body"] = ["contentType": "text", "content": .string(notes)] }
        if draft.wantsCall { body["isOnlineMeeting"] = true }
        return .object(body)
    }

    static func action(for reply: EventReply) -> String? {
        switch reply {
        case .accepted: "accept"
        case .declined: "decline"
        case .tentative: "tentativelyAccept"
        case .pending: nil
        }
    }

    /// All-day events are midnights of whoever made them, which are another hour for who is in another zone. The nearest
    /// midnight is their day.
    private static func date(_ value: JSONValue?, isAllDay: Bool, timeZone: TimeZone) -> Date? {
        guard isAllDay else { return DateReader(timeZone: timeZone).read(value)?.date }
        guard let written = DateReader(timeZone: .gmt).read(value?["dateTime"])?.date else { return nil }
        var plain = Foundation.Calendar(identifier: .gregorian), own = plain
        (plain.timeZone, own.timeZone) = (.gmt, timeZone)
        return own.date(from: plain.dateComponents([.year, .month, .day], from: written.addingTimeInterval(43_200)))
    }
}
