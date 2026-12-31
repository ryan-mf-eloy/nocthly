import Foundation
import NocthlyCore

/// Events and free times.
enum CalendarMapper {
    static func google(_ payload: Payload, _ context: WidgetContext) -> WidgetModel? {
        guard let json = payload.json else { return nil }
        if let calendars = json.items("calendars") {
            return context.list(calendars.enumerated().map { index, item in
                var row = GenericMapper.row(item, index: index, context)
                row.symbol = "calendar"
                return row
            }, place: "")
        }
        if let free = free(json, context) { return free }
        let items = json.items("events", "items") ?? json.list ?? [json.find("event") ?? json]
        let events = items.prefix(WidgetContext.rowLimit).enumerated().compactMap { event($1, index: $0, context) }
        guard !events.isEmpty else { return nil }
        if events.count == 1, json.items("events", "items") == nil {
            return context.widget(.events(events), title: events[0].title, url: GenericMapper.page(json.find("event") ?? json))
        }
        return widget(events, context)
    }

    /// From any service, when most of `items` have a title, a start and an end within a few days.
    static func list(_ items: [JSONValue], _ context: WidgetContext) -> WidgetModel? {
        let events = items.prefix(WidgetContext.rowLimit).enumerated().compactMap { index, item -> CalendarEvent? in
            guard item.find("summary", "title", "name", "subject") != nil, item.find("end", "endTime", "endDateTime", "endDate", "endAt") != nil,
                let event = event(item, index: index, context), event.end.timeIntervalSince(event.start) <= 3 * 86_400
            else { return nil }
            return event
        }
        guard !events.isEmpty, events.count * 2 >= min(items.count, WidgetContext.rowLimit) else { return nil }
        return widget(events, context)
    }

    static func free(_ json: JSONValue, _ context: WidgetContext) -> WidgetModel? {
        guard let slots = json.items("timeSlots", "freeSlots", "availableSlots", "slots", "suggestions", "availability") else { return nil }
        let times = slots.prefix(WidgetContext.rowLimit).compactMap { slot -> DateInterval? in
            guard let start = context.dates.read(slot.find("start", "startTime", "startDateTime")), start.hasTime,
                let end = context.date(slot.find("end", "endTime", "endDateTime")), end > start.date
            else { return nil }
            return DateInterval(start: start.date, end: end)
        }
        guard !times.isEmpty else { return nil }
        var made = context.widget(.events([]), title: L("Horários livres", "Free times"))
        made.freeTimes = times.sorted()
        return made
    }

    private static func widget(_ events: [CalendarEvent], _ context: WidgetContext) -> WidgetModel {
        context.widget(.events(events.sorted { ($0.start, $0.id) < ($1.start, $1.id) }), title: L("Eventos", "Events"))
    }

    private static func event(_ item: JSONValue, index: Int, _ context: WidgetContext) -> CalendarEvent? {
        guard item.text("status")?.lowercased() != "cancelled",
            let start = context.dates.read(item.find("start", "startTime", "startDateTime", "startDate", "startAt"))
        else { return nil }
        let end = context.date(item.find("end", "endTime", "endDateTime", "endDate", "endAt"))
        let isAllDay = item.find("isAllDay", "allDay")?.boolValue ?? !start.hasTime
        let entries = item.find("conferenceData")?.items("entryPoints") ?? []
        let location = item.find("location")
        let join = [
            item.find("conferenceUrl", "hangoutLink", "joinUrl", "meetingUrl"), item.find("onlineMeeting")?.find("joinUrl"),
            item.find("conferenceData")?.find("videoEntryPoint")?.find("uri"),
            entries.first { $0.text("entryPointType") == "video" }?.find("uri"), location,
        ].lazy.compactMap { WebAddress.media($0) }.first
        let color = GenericMapper.color(item.text("colorHex", "backgroundColor"))
            ?? GenericMapper.color(item.find("label")?.text("backgroundColor")) ?? item.text("colorId").flatMap { googleColors[$0] }
        // Rooms are invited like people, and who asks knows that they are there themselves.
        let guests = (item.items("attendees", "participants") ?? []).prefix(40)
        let rooms = guests.filter { $0.find("resource")?.boolValue == true }.compactMap(\.displayText)
        let people = guests.filter { $0.find("resource")?.boolValue != true && $0.find("self")?.boolValue != true }
        var event = CalendarEvent(
            id: item.text("id", "eventId") ?? "event-\(index)",
            title: context.clipped(item.text("summary", "title", "name", "subject") ?? L("Sem título", "Untitled"), 200),
            start: start.date, end: max(end ?? start.date.addingTimeInterval(isAllDay ? 86_400 : 3600), start.date),
            isAllDay: isAllDay, calendarName: item.text("calendarName") ?? "",
            attendees: people.prefix(20).compactMap { $0.text("displayName", "name", "email") ?? $0.displayText },
            joinURL: join, location: (location?.displayText ?? rooms.first).map { context.clipped($0, 120) }, url: GenericMapper.page(item)
        )
        if let color { event.colorHex = color }
        // An invitation: the person is on the list, and somebody else made it.
        let own = guests.first { $0.find("self")?.boolValue == true }
        if let own, item.find("organizer")?.find("self")?.boolValue != true, let thing = Things.event(item, context) {
            event.reply = own.text("responseStatus").flatMap { answers[$0] } ?? .pending
            let actions = context.actions(on: thing)
            event.actions = actions.isEmpty ? nil : actions
        }
        return event
    }

    private static let answers: [String: EventReply] = [
        "needsAction": .pending, "accepted": .accepted, "declined": .declined, "tentative": .tentative,
    ]

    /// The colours that Google gives numbers to.
    private static let googleColors = [
        "1": "#7986CB", "2": "#33B679", "3": "#8E24AA", "4": "#E67C73", "5": "#F6BF26", "6": "#F4511E", "7": "#039BE5",
        "8": "#8A8A8A", "9": "#3F51B5", "10": "#0B8043", "11": "#D50000",
    ]
}
