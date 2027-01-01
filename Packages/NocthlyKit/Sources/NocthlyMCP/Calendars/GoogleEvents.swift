import Foundation
import NocthlyCore

/// What the tools of Google Calendar answer.
/// https://developers.google.com/workspace/calendar/api/v3/reference/mcp/tools_list/list_events
enum GoogleEvents {
    struct Calendar: Hashable, Sendable {
        /// An address. That of the main calendar is the one of the account.
        var id: String
        var name: String

        /// Made by somebody, and not the one that a person has.
        var isShared: Bool { id.lowercased().hasSuffix("calendar.google.com") }
    }

    static func calendars(_ json: JSONValue) -> [Calendar] {
        (json["calendars"]?.arrayValue ?? []).compactMap { item in
            guard let id = item["id"]?.stringValue, !id.isEmpty else { return nil }
            return Calendar(id: id, name: item.text("summary") ?? id)
        }
    }

    /// The account of the calendars, when only one of them can be it.
    static func address(in calendars: [Calendar]) -> String? {
        let own = calendars.filter { !$0.isShared && $0.id.contains("@") }
        return own.count == 1 ? own.first?.id : nil
    }

    /// - Parameters:
    ///   - calendar: how the hub knows it. The events take its name, colour and identifiers.
    ///   - canReply: whether the answers in this calendar are those of the person.
    ///   - isShared: it is of somebody else.
    static func events(
        _ json: JSONValue, in calendar: CalendarAccount.Item, of accountID: String, canReply: Bool, isShared: Bool = false, period: DateInterval, timeZone: TimeZone
    ) -> [CalendarEvent] {
        let isOnlyBusy = Self.isOnlyBusy(json)
        let items = json["events"]?.arrayValue ?? [], dates = DateReader(timeZone: timeZone)
        // A single occurrence that was moved or changed comes on its own.
        let exceptions = Set(items.compactMap { item -> Occurrence? in
            guard let series = item["recurringEventId"]?.stringValue, let start = dates.read(item["originalStartTime"]) else { return nil }
            return Occurrence(series: series, start: start.date)
        })
        return items.flatMap { item -> [CalendarEvent] in
            guard var event = event(item, dates: dates, isShared: isShared, isOnlyBusy: isOnlyBusy) else { return [] }
            event.calendarName = calendar.name
            if isShared { event.isShared = true }
            if event.colorHex.isEmpty { event.colorHex = calendar.colorHex }
            event.accountID = accountID
            event.calendarID = calendar.id
            if !canReply { event.reply = nil }
            guard item["recurringEventId"]?.stringValue == nil, let rules = item["recurrence"]?.arrayValue?.compactMap(\.stringValue), !rules.isEmpty else {
                return [event]
            }
            // The series itself, whose times are those of the first occurrence. What each one is called is not documented,
            // so they cannot be answered from here.
            event.reply = nil
            let length = event.end.timeIntervalSince(event.start)
            return RecurrenceText(rules, timeZone: zone(of: item) ?? timeZone)
                .starts(from: event.start, touching: period, lasting: length)
                .filter { !exceptions.contains(Occurrence(series: item["id"]?.stringValue ?? "", start: $0)) }
                .map { start in
                    var occurrence = event
                    occurrence.id = "\(event.id)@\(Int(start.timeIntervalSince1970))"
                    occurrence.start = start
                    occurrence.end = event.isAllDay ? Self.day(after: length, from: start, in: timeZone) : start.addingTimeInterval(length)
                    return occurrence
                }
        }
    }

    /// Whoever shares it only tells when they are busy.
    static func isOnlyBusy(_ json: JSONValue) -> Bool { json["accessRole"]?.stringValue == "freeBusyReader" }

    private struct Occurrence: Hashable {
        var series: String
        var start: Date
    }

    /// A day may have 23 or 25 hours.
    private static func day(after length: TimeInterval, from start: Date, in timeZone: TimeZone) -> Date {
        var calendar = Foundation.Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: .day, value: max(Int((length / 86_400).rounded()), 1), to: start) ?? start.addingTimeInterval(length)
    }

    private static func zone(of item: JSONValue) -> TimeZone? {
        item["start"]?["timeZone"]?.stringValue.flatMap(TimeZone.init(identifier:))
    }

    private static func event(_ item: JSONValue, dates: DateReader, isShared: Bool, isOnlyBusy: Bool) -> CalendarEvent? {
        guard item["status"]?.stringValue != "cancelled", let start = dates.read(item["start"]),
              // Of what is private only the hours may come.
              let id = item["id"]?.stringValue ?? (isShared ? "busy\(Int(start.date.timeIntervalSince1970))" : nil)
        else { return nil }
        let end = dates.read(item["end"])?.date ?? start.date.addingTimeInterval(start.hasTime ? 3600 : 86_400)
        let people = (item["attendees"]?.arrayValue ?? []).prefix(100)
        let me = people.first { $0["self"]?.boolValue == true }
        let isMine = item["organizer"]?["self"]?.boolValue == true || me?["organizer"]?.boolValue == true
        let series = item["recurringEventId"]?.stringValue ?? id, location = item.text("location")
        var event = CalendarEvent(
            // The series before the "@", and what is answered after it.
            id: "\(series)@\(id)", title: item.text("summary").map { String($0.prefix(300)) } 
                ?? (isOnlyBusy || (isShared && item["visibility"]?.stringValue == "private") ? L("Ocupado", "Busy") : L("Sem título", "Untitled")),
            start: start.date, end: max(end, start.date), isAllDay: !start.hasTime,
            attendees: people.filter { (isShared || $0["self"]?.boolValue != true) && $0["resource"]?.boolValue != true }.prefix(30)
                .compactMap { $0.text("displayName", "email") },
            joinURL: [item["conferenceData"]?["videoEntryPoint"]?["uri"], item["conferenceUrl"]].lazy.compactMap { WebAddress.media($0) }.first
                ?? MeetingLink.find(in: [item["location"]?.stringValue, item["description"]?.stringValue]),
            location: location.map { String($0.prefix(200)) }, url: WebAddress.page(item["htmlLink"]),
            uid: isFromGoogle(series) ? "\(series)@google.com" : nil, reply: isMine ? nil : me.flatMap { reply($0["responseStatus"]) }
        )
        event.colorHex = item["label"]?["backgroundColor"]?.stringValue.flatMap(GenericMapper.color)
            ?? item.text("colorId").flatMap { CalendarMapper.googleColors[$0] } ?? ""
        return event
    }

    /// An invitation from another service comes with an identifier of that service, put in Google's letters.
    private static func isFromGoogle(_ id: String) -> Bool { !id.hasPrefix("_") }

    private static func reply(_ status: JSONValue?) -> EventReply? {
        switch status?.stringValue {
        case "needsAction": .pending
        case "accepted": .accepted
        case "declined": .declined
        case "tentative": .tentative
        default: nil
        }
    }

    static func status(of reply: EventReply) -> String? {
        switch reply {
        case .accepted: "accepted"
        case .declined: "declined"
        case .tentative: "tentative"
        case .pending: nil
        }
    }

    /// The tool does not say the colours of the calendars, so each one gets one of Google's, the same at every launch, and no
    /// two the same while there are enough.
    static func colors(of calendars: [Calendar], main: String?) -> [String] {
        let blue = "#039BE5", others = ["#33B679", "#8E24AA", "#E67C73", "#F6BF26", "#F4511E", "#7986CB", "#0B8043", "#D50000"]
        var free = Set(others)
        return calendars.map { calendar in
            guard calendar.id != main else { return blue }
            // `hashValue` is another one at each launch.
            let hash = calendar.id.lowercased().utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }
            let start = Int(hash % UInt32(others.count)), order = others[start...] + others[..<start]
            if free.isEmpty { free = Set(others) }
            let color = order.first(where: free.contains) ?? blue
            free.remove(color)
            return color
        }
    }
}
